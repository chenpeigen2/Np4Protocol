import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../bridge/np4_bridge.dart';
import 'chat_history.dart';
import 'contact_aliases.dart';
import 'date_label.dart';
import 'peer_label.dart';
import 'theme.dart';

class _ChatMessage {
  _ChatMessage({
    required this.sender,
    required this.text,
    required this.time,
    required this.mine,
    this.verified = false,
    this.msgId,
    this.delivered = false,
  });

  final String sender;
  final String text;
  final DateTime time;
  final bool mine;
  // Incoming only: the pairwise auth tag matched a known contact. Our own
  // echoed messages never carry it.
  final bool verified;

  /// Bridge-assigned id for outgoing messages; a matching ack event flips
  /// [delivered] (queued → ✓✓ delivered).
  final String? msgId;
  bool delivered;

  String get shortSender => shortPeerId(sender, max: 14);
}

String _shortPeer(String peerId, [int max = 16]) =>
    shortPeerId(peerId, max: max);

/// Mix-routed chat. The peer appears as "anonymous" unless the sender-auth
/// tag attributes them; our own messages are echoed locally. Delivery is
/// best-effort: offline peers lose the message.
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.client,
    required this.bootstrap,
    this.historyPath = '',
    this.aliasesPath = '',
  });

  final Np4Client client;
  final String bootstrap;
  // <identity>.chatlog when provided; empty disables persistence (tests).
  final String historyPath;
  // <identity>.aliases.json when provided; empty disables persistence.
  final String aliasesPath;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final _messages = <_ChatMessage>[];
  final _destCtrl = TextEditingController();
  final _peers = <PeerEntry>[];
  int _relayCount = 0;
  StreamSubscription<Np4Incoming>? _sub;
  Timer? _peersTimer;
  bool _sending = false;
  String? _sendError;
  // Chat history lives next to the identity file (same trust boundary,
  // same backup story) — see ChatHistory.
  ChatHistory? _history;
  ContactAliases? _aliasStore;
  Map<String, String> _aliases = {};

  @override
  void initState() {
    super.initState();
    _sub = widget.client.messages.listen(_onIncoming, onError: (Object e) {
      _toast('接收异常：$e');
    });
    _inputCtrl.addListener(_onComposerChanged);
    _destCtrl.addListener(_onComposerChanged);
    if (widget.historyPath.isNotEmpty) {
      _history = ChatHistory(widget.historyPath);
      _loadHistory();
    }
    if (widget.aliasesPath.isNotEmpty) {
      _aliasStore = ContactAliases(widget.aliasesPath);
      _aliases = _aliasStore!.load();
    }
    _refreshPeers();
    // Peer liveness: discovery records churn as nodes join and leave.
    _peersTimer =
        Timer.periodic(const Duration(seconds: 30), (_) => _refreshPeers());
  }

  void _onComposerChanged() {
    if (!mounted) return;
    setState(() {
      if (_sendError != null) _sendError = null;
    });
  }

  Future<void> _refreshPeers() async {
    try {
      final peers = await widget.client.listPeers();
      if (!mounted) return;
      // Dedupe by peer ID, keep relays out of the contact picker — they are
      // infrastructure, and messaging the sole relay is impossible.
      final deduped = <String, PeerEntry>{};
      var relays = 0;
      for (final p in peers) {
        if (p.isRelay) {
          relays++;
        } else {
          deduped.putIfAbsent(p.peerId, () => p);
        }
      }
      setState(() {
        _relayCount = relays;
        _peers
          ..clear()
          ..addAll(deduped.values);
      });
      debugPrint('[np4] peers online: ${_peers.length}');
    } catch (_) {
      // Transient DHT state; the next refresh retries.
    }
  }

  @override
  void dispose() {
    _peersTimer?.cancel();
    _sub?.cancel();
    _inputCtrl.removeListener(_onComposerChanged);
    _destCtrl.removeListener(_onComposerChanged);
    _inputCtrl.dispose();
    _destCtrl.dispose();
    _scrollCtrl.dispose();
    widget.client.dispose();
    super.dispose();
  }

  void _loadHistory() {
    final history = _history;
    if (history == null) return;
    final loaded = <_ChatMessage>[];
    for (final entry in history.load()) {
      final mine = (entry['mine'] as bool?) ?? false;
      final verified = (entry['verified'] as bool?) ?? false;
      final sender = (entry['sender'] as String?) ?? 'anonymous';
      var time = DateTime.now();
      try {
        time = DateTime.parse(entry['ts'] as String);
      } catch (_) {}
      loaded.add(_ChatMessage(
        sender: sender,
        text: (entry['content'] as String?) ?? '',
        time: time,
        mine: mine,
        verified: verified,
        msgId: entry['msg_id'] as String?,
        delivered: (entry['delivered'] as bool?) ?? false,
      ));
    }
    if (loaded.isEmpty) return;
    _messages.addAll(loaded);
    _scrollToBottom();
  }

  void _record(_ChatMessage m) {
    _history?.append({
      'mine': m.mine,
      'sender': m.sender,
      'verified': m.verified,
      'delivered': m.delivered,
      'content': m.text,
      'ts': m.time.toIso8601String(),
      if (m.msgId != null) 'msg_id': m.msgId,
    });
  }

  void _onIncoming(Np4Incoming msg) {
    if (msg.isAck) {
      // Delivery receipt: flip the matching outgoing bubble to delivered.
      debugPrint('[np4] delivered ${msg.content} (acked by ${msg.sender})');
      final ackedId = msg.content;
      var changed = false;
      for (final m in _messages) {
        if (m.msgId == ackedId && !m.delivered) {
          m.delivered = true;
          changed = true;
        }
      }
      if (!changed) return;
      if (ackedId.isNotEmpty) _history?.markDelivered(ackedId);
      setState(() {});
      return;
    }
    // Debug builds log delivery so attached tooling (flutter run) can verify
    // end-to-end flow without touching the UI.
    debugPrint(
        '[np4] message received from ${msg.sender} (verified=${msg.verified}): ${msg.content}');
    setState(() {
      _messages.add(_ChatMessage(
        sender: msg.sender,
        text: msg.content,
        time: DateTime.now(),
        mine: false,
        verified: msg.verified,
      ));
    });
    _record(_messages.last);
    _scrollToBottom();
  }

  Future<void> _send() async {
    if (_sending) return;
    final text = _inputCtrl.text.trim();
    final dest = _destCtrl.text.trim();
    if (text.isEmpty || dest.isEmpty) return;
    // Delivery is best-effort: a destination outside the online list is most
    // likely dead or stale, and the message will be silently lost. Say so.
    if (!_peers.any((p) => p.peerId == dest)) {
      final go = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('可能无法送达'),
          content: Text('对方 ${_shortPeer(dest, 24)} 不在当前在线列表中：\n'
              '对方可能已离线，或地址已过期。\n'
              '消息仍会进入匿名队列，但大概率丢失。仍要发送吗？'),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消')),
            TextButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('仍要发送')),
          ],
        ),
      );
      if (go != true) return;
    }
    setState(() {
      _sending = true;
      _sendError = null;
    });
    try {
      final msgId = await widget.client.send(dest, text);
      unawaited(HapticFeedback.mediumImpact());
      setState(() {
        _messages.add(_ChatMessage(
          sender: 'me',
          text: text,
          time: DateTime.now(),
          mine: true,
          msgId: msgId,
        ));
        _record(_messages.last);
      });
      _inputCtrl.clear();
      _scrollToBottom();
    } catch (e) {
      if (mounted) {
        setState(() => _sendError = '发送失败：$e');
        _scrollToBottom();
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // -- presentation ---------------------------------------------------------

  String get _statusLine => _relayCount == 0
      ? '无在线中继 · 发送会失败'
      : '联系人 ${_peers.length} · 中继 $_relayCount';

  String _aliasFor(String peerId) => _aliases[peerId] ?? '';

  String _labelForPeer(String peerId, {int max = 14}) =>
      _aliasFor(peerId).isNotEmpty
          ? _aliasFor(peerId)
          : shortPeerId(peerId, max: max);

  String _destLabel(String peerId) {
    final alias = _aliasFor(peerId);
    if (alias.isNotEmpty) {
      return '$alias · ${shortPeerId(peerId, max: 12)}';
    }
    return shortPeerId(peerId, max: 28);
  }

  void _setAlias(String peerId, String alias) {
    final clean = ContactAliases.sanitize(alias);
    setState(() {
      if (clean.isEmpty) {
        _aliases.remove(peerId);
      } else {
        _aliases[peerId] = clean;
      }
    });
    _aliasStore?.save(_aliases);
  }

  Future<void> _editAlias(String peerId) async {
    final ctrl = TextEditingController(text: _aliasFor(peerId));
    final result = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('联系人备注'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: ContactAliases.maxLength,
          decoration: const InputDecoration(
            hintText: '例如：家人 / 项目群（留空清除）',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(ctrl.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result != null && mounted) _setAlias(peerId, result);
  }

  String get _destHint {
    final dest = _destCtrl.text.trim();
    if (dest.isEmpty) return '选择在线联系人；也可以粘贴对方的 Peer ID';
    if (_peers.any((p) => p.peerId == dest)) {
      return '在线 · 消息会进入匿名队列，送达后显示已送达';
    }
    return '不在当前在线列表 · 对方可能离线或地址已过期';
  }

  Color get _destHintColor {
    final dest = _destCtrl.text.trim();
    if (dest.isEmpty) return Np4Colors.textFaint;
    if (_peers.any((p) => p.peerId == dest)) return Np4Colors.textMuted;
    return Np4Colors.warn;
  }

  void _showPeerPicker() {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '在线联系人',
                          style: TextStyle(
                            color: Np4Colors.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(height: 3),
                        Text(
                          '列表每 30 秒自动刷新',
                          style: TextStyle(
                              color: Np4Colors.textFaint, fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Np4Colors.accentContainer,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${_peers.length}',
                      style: const TextStyle(
                        color: Np4Colors.accent,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (_peers.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 30),
                  child: Column(
                    children: [
                      Icon(Icons.group_outlined,
                          size: 34, color: Np4Colors.textFaint),
                      SizedBox(height: 12),
                      Text(
                        '还没有在线联系人',
                        style: TextStyle(
                            color: Np4Colors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600),
                      ),
                      SizedBox(height: 5),
                      Text(
                        '等待其他节点上线，或点击刷新。',
                        style:
                            TextStyle(color: Np4Colors.textFaint, fontSize: 12),
                      ),
                    ],
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _peers.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1, color: Np4Colors.border),
                    itemBuilder: (ctx, i) {
                      final p = _peers[i];
                      final alias = _aliasFor(p.peerId);
                      return InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          Navigator.of(sheetCtx).pop();
                          _destCtrl.text = p.peerId;
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 11),
                          child: Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: Np4Colors.accentContainer,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: Np4Colors.accent
                                        .withValues(alpha: 0.24),
                                  ),
                                ),
                                child: const Icon(Icons.person_outline,
                                    size: 19, color: Np4Colors.accent),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      alias.isNotEmpty
                                          ? alias
                                          : _shortPeer(p.peerId),
                                      style: const TextStyle(
                                        color: Np4Colors.textPrimary,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      alias.isNotEmpty
                                          ? '${_shortPeer(p.peerId, 20)} · 在线'
                                          : '在线 · 可发送',
                                      style: const TextStyle(
                                          color: Np4Colors.textFaint,
                                          fontSize: 11.5),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.edit_outlined, size: 18),
                                color: Np4Colors.textMuted,
                                tooltip: '设置备注',
                                onPressed: () {
                                  Navigator.of(sheetCtx).pop();
                                  _editAlias(p.peerId);
                                },
                              ),
                              const Icon(Icons.chevron_right_rounded,
                                  size: 20, color: Np4Colors.textFaint),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmClearHistory() async {
    if (_sending) {
      _toast('消息发送中，请稍后再清空');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('清空聊天记录？'),
        content: const Text(
          '只删除本机保存的消息，不会影响身份或对方。此操作无法撤销。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Np4Colors.danger),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _history?.clear();
    setState(() => _messages.clear());
    _toast('聊天记录已清空');
  }

  void _showIdentitySheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(Icons.fingerprint_rounded,
                      size: 22, color: Np4Colors.accent),
                  SizedBox(width: 10),
                  Text(
                    '我的匿名身份',
                    style: TextStyle(
                      color: Np4Colors.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                '把这段 Peer ID 发给对方，对方才能寻址你。',
                style: TextStyle(
                    color: Np4Colors.textMuted, fontSize: 12.5, height: 1.5),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Np4Colors.surfaceHigh,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Np4Colors.border),
                ),
                child: SelectableText(
                  widget.client.peerId,
                  style: const TextStyle(
                    color: Np4Colors.textPrimary,
                    fontSize: 12.5,
                    height: 1.5,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: widget.client.peerId));
                  Navigator.of(sheetCtx).pop();
                  _toast('已复制 Peer ID');
                },
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: const Text('复制 Peer ID'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Widget _dateDivider(String label) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
      child: Row(
        children: [
          Expanded(child: Container(height: 1, color: Np4Colors.border)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              label,
              style: const TextStyle(
                color: Np4Colors.textFaint,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(child: Container(height: 1, color: Np4Colors.border)),
        ],
      ),
    );
  }

  Widget _bubble(_ChatMessage m) {
    final mine = m.mine;
    final maxWidth =
        (MediaQuery.sizeOf(context).width * 0.78).clamp(220.0, 520.0);
    final time =
        '${m.time.hour.toString().padLeft(2, '0')}:${m.time.minute.toString().padLeft(2, '0')}';
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 14),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
        constraints: BoxConstraints(maxWidth: maxWidth),
        decoration: BoxDecoration(
          color: mine ? Np4Colors.accentContainer : Np4Colors.surfaceHigh,
          border: Border.all(
            color: mine
                ? Np4Colors.accent.withValues(alpha: 0.28)
                : Np4Colors.border,
          ),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(mine ? 16 : 4),
            bottomRight: Radius.circular(mine ? 4 : 16),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!mine) ...[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    m.verified
                        ? Icons.verified_rounded
                        : Icons.warning_amber_rounded,
                    size: 13,
                    color: m.verified ? Np4Colors.accent : Np4Colors.warn,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      m.verified ? '已验证 · ${_labelForPeer(m.sender)}' : '未验证来源',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: m.verified ? Np4Colors.accent : Np4Colors.warn,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
            ],
            Text(
              m.text,
              style: const TextStyle(
                color: Np4Colors.textPrimary,
                fontSize: 15,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    time,
                    style: const TextStyle(
                        color: Np4Colors.textFaint, fontSize: 10),
                  ),
                  if (mine) ...[
                    const SizedBox(width: 7),
                    Icon(
                      m.delivered
                          ? Icons.done_all_rounded
                          : Icons.schedule_rounded,
                      size: 12,
                      color:
                          m.delivered ? Np4Colors.accent : Np4Colors.textFaint,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      m.delivered ? '已送达' : '已进入队列',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                        color: m.delivered
                            ? Np4Colors.accent
                            : Np4Colors.textFaint,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget get _emptyState {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                color: Np4Colors.surface,
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: Np4Colors.border),
              ),
              child: const Icon(Icons.shield_outlined,
                  size: 38, color: Np4Colors.accent),
            ),
            const SizedBox(height: 18),
            const Text(
              '开始一段匿名对话',
              style: TextStyle(
                color: Np4Colors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 7),
            const Text(
              '从下方选择在线联系人，消息经混洗网络送达。\n对方的身份只在验证标签通过后显示。',
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: Np4Colors.textMuted, fontSize: 12.5, height: 1.6),
            ),
          ],
        ),
      ),
    );
  }

  Widget get _composer {
    final dest = _destCtrl.text.trim();
    final destKnown = _peers.any((p) => p.peerId == dest);
    final canSend =
        !_sending && dest.isNotEmpty && _inputCtrl.text.trim().isNotEmpty;
    return Container(
      decoration: const BoxDecoration(
        color: Np4Colors.surface,
        border: Border(top: BorderSide(color: Np4Colors.border)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Text(
                '发送给',
                style: TextStyle(
                  color: Np4Colors.textMuted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _showPeerPicker,
                  child: Container(
                    height: 42,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: Np4Colors.surfaceHigh,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: dest.isEmpty
                            ? Np4Colors.border
                            : (destKnown
                                ? Np4Colors.accent.withValues(alpha: 0.45)
                                : Np4Colors.warn.withValues(alpha: 0.45)),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.person_outline_rounded,
                            size: 17,
                            color: dest.isEmpty
                                ? Np4Colors.textFaint
                                : (destKnown
                                    ? Np4Colors.accent
                                    : Np4Colors.warn)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            dest.isEmpty ? '选择在线联系人' : _destLabel(dest),
                            style: TextStyle(
                              fontSize: 13,
                              color: dest.isEmpty
                                  ? Np4Colors.textFaint
                                  : Np4Colors.textPrimary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const Icon(Icons.expand_more_rounded,
                            size: 18, color: Np4Colors.textFaint),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                icon: const Icon(Icons.refresh_rounded, size: 19),
                tooltip: '刷新在线节点',
                onPressed: _refreshPeers,
                style: IconButton.styleFrom(
                  backgroundColor: Np4Colors.surfaceHigh,
                  foregroundColor: Np4Colors.textMuted,
                  side: const BorderSide(color: Np4Colors.border),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                  minimumSize: const Size(42, 42),
                  fixedSize: const Size(42, 42),
                  padding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(3, 6, 3, 9),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _destHint,
                style: TextStyle(color: _destHintColor, fontSize: 11.5),
              ),
            ),
          ),
          if (_sendError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(3, 0, 3, 9),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 1),
                    child: Icon(Icons.error_outline_rounded,
                        size: 14, color: Np4Colors.danger),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _sendError!,
                      style: const TextStyle(
                        color: Np4Colors.danger,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Container(
            decoration: BoxDecoration(
              color: Np4Colors.surfaceHigh,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Np4Colors.border),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputCtrl,
                    enabled: !_sending,
                    onSubmitted: (_) => _send(),
                    style: const TextStyle(
                        color: Np4Colors.textPrimary, fontSize: 15),
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    decoration: const InputDecoration(
                      hintText: '输入消息…',
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      contentPadding: EdgeInsets.fromLTRB(14, 12, 8, 12),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(5),
                  child: Tooltip(
                    message: '发送',
                    child: Material(
                      color: canSend
                          ? Np4Colors.accent
                          : Np4Colors.surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: canSend ? _send : null,
                        child: SizedBox(
                          width: 42,
                          height: 42,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 160),
                            child: _sending
                                ? const Padding(
                                    key: ValueKey('sending'),
                                    padding: EdgeInsets.all(12),
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Np4Colors.textFaint,
                                    ),
                                  )
                                : Icon(
                                    Icons.arrow_upward_rounded,
                                    key: const ValueKey('send'),
                                    color: canSend
                                        ? Np4Colors.onAccent
                                        : Np4Colors.textFaint,
                                    size: 22,
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        titleSpacing: 16,
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: Np4Colors.accentContainer,
                borderRadius: BorderRadius.circular(11),
                border:
                    Border.all(color: Np4Colors.accent.withValues(alpha: 0.28)),
              ),
              child: const Icon(Icons.shield_outlined,
                  size: 18, color: Np4Colors.accent),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    '匿名会话',
                    style: TextStyle(
                      color: Np4Colors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _relayCount == 0
                              ? Np4Colors.danger
                              : Np4Colors.accent,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          _statusLine,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: _relayCount == 0
                                ? Np4Colors.danger
                                : Np4Colors.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.fingerprint_rounded, size: 21),
            color: Np4Colors.textMuted,
            tooltip: '我的 Peer ID',
            onPressed: _showIdentitySheet,
          ),
          PopupMenuButton<String>(
            tooltip: '更多',
            icon: const Icon(Icons.more_vert_rounded, size: 21),
            color: Np4Colors.textMuted,
            onSelected: (value) {
              if (value == 'clear') _confirmClearHistory();
            },
            itemBuilder: (_) => [
              PopupMenuItem<String>(
                value: 'clear',
                enabled: !_sending,
                child: const Row(
                  children: [
                    Icon(Icons.delete_sweep_outlined,
                        size: 18, color: Np4Colors.danger),
                    SizedBox(width: 10),
                    Text(
                      '清空聊天记录',
                      style: TextStyle(color: Np4Colors.danger, fontSize: 13.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(width: 4),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: Np4Colors.border),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: _messages.isEmpty
                ? _emptyState
                : SelectionArea(
                    child: ListView.builder(
                      controller: _scrollCtrl,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      itemCount: _messages.length,
                      itemBuilder: (context, i) {
                        final message = _messages[i];
                        final showDate = i == 0 ||
                            !_sameDay(_messages[i - 1].time, message.time);
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (showDate)
                              _dateDivider(dateDividerLabel(message.time)),
                            _bubble(message),
                          ],
                        );
                      },
                    ),
                  ),
          ),
          SafeArea(top: false, child: _composer),
        ],
      ),
    );
  }
}
