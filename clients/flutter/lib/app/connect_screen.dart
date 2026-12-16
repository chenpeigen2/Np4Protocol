import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../bridge/np4_bridge.dart';
import '../bridge/np4_ffi.dart';
import 'chat_screen.dart';
import 'connection_settings.dart';
import 'theme.dart';
import 'transitions.dart';
import 'validation.dart';

/// Build-time demo/dev hooks (flutter run --dart-define=...):
///   NP4_BOOTSTRAP=multiaddr  prefills the bootstrap field
///   NP4_AUTOCONNECT=1        connects immediately after launch
const _kEnvBootstrap = String.fromEnvironment('NP4_BOOTSTRAP');
// --dart-define=NP4_AUTOCONNECT=1: bool.fromEnvironment only parses the
// literal "true", so read the string and accept the common truthy spellings.
final _kEnvAutoConnect = const ['1', 'true']
    .contains(const String.fromEnvironment('NP4_AUTOCONNECT'));

/// First-run screen: point the client at a bootstrap node and join.
class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key});

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  final _bootstrapCtrl = TextEditingController();
  final _hopsCtrl = TextEditingController(text: '1');
  bool _connecting = false;
  String _status = '';

  @override
  void initState() {
    super.initState();
    if (_kEnvBootstrap.isNotEmpty) {
      _bootstrapCtrl.text = _kEnvBootstrap;
    } else {
      _restoreLastConnection();
    }
    if (_kEnvAutoConnect && _kEnvBootstrap.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _connect());
    }
  }

  Future<void> _restoreLastConnection() async {
    try {
      final support = await getApplicationSupportDirectory();
      final saved = ConnectionSettings(
        '${support.path}/np4_connection.json',
      ).load();
      if (!mounted || saved == null || _kEnvBootstrap.isNotEmpty) return;
      setState(() {
        _bootstrapCtrl.text = saved.bootstrap;
        _hopsCtrl.text = '${saved.hops}';
      });
    } catch (_) {
      // Path provider unavailable (tests) or storage unreadable — ignore.
    }
  }

  @override
  void dispose() {
    _bootstrapCtrl.dispose();
    _hopsCtrl.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final bootstrap = _bootstrapCtrl.text.trim();
    final bootstrapError = validateBootstrap(bootstrap);
    if (bootstrapError != null) {
      _showError(bootstrapError);
      return;
    }
    final hopsError = validateHops(_hopsCtrl.text);
    if (hopsError != null) {
      _showError(hopsError);
      return;
    }
    final hops =
        int.parse(_hopsCtrl.text.trim().isEmpty ? '1' : _hopsCtrl.text.trim());
    setState(() {
      _connecting = true;
      _status = '正在创建节点，加载身份并启动网络…';
    });

    try {
      final support = await getApplicationSupportDirectory();
      ConnectionSettings('${support.path}/np4_connection.json')
          .save(bootstrap: bootstrap, hops: hops);
      final identityPath = '${support.path}/np4_identity';
      final client = await connectFfi(Np4Config(
        identityPath: identityPath,
        bootstrap: bootstrap,
        hops: hops,
      ));
      debugPrint('[np4] connected as ${client.peerId}');
      setState(() => _status = '已连接，正在向 DHT 发布密钥…');
      // publish_keys already ran inside connect(); hand off immediately.
      if (!mounted) return;
      Navigator.of(context).pushReplacement(FadeSlideRoute(
        builder: (_) => ChatScreen(
          client: client,
          bootstrap: bootstrap,
          historyPath: '$identityPath.chatlog',
          aliasesPath: '$identityPath.aliases.json',
        ),
      ));
    } catch (e) {
      if (!mounted) return;
      _showError('连接失败：$e');
      setState(() {
        _connecting = false;
        _status = '';
      });
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0C1424), Np4Colors.bg, Color(0xFF080D18)],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (ctx, constraints) {
              final wide = constraints.maxWidth >= 760;
              if (wide) {
                return Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 48, vertical: 32),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1060),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(right: 64),
                              child: _brandPanel(compact: false),
                            ),
                          ),
                          SizedBox(width: 420, child: _connectCard()),
                        ],
                      ),
                    ),
                  ),
                );
              }
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: constraints.maxHeight - 48 > 0
                        ? constraints.maxHeight - 48
                        : 0,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _brandPanel(compact: true),
                          const SizedBox(height: 26),
                          _connectCard(),
                          const SizedBox(height: 16),
                          const _LocalNote(),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _brandPanel({required bool compact}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 60,
          height: 60,
          decoration: BoxDecoration(
            color: Np4Colors.accentContainer,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Np4Colors.accent.withValues(alpha: 0.30)),
          ),
          child: const Icon(Icons.shield_outlined,
              size: 30, color: Np4Colors.accent),
        ),
        const SizedBox(height: 22),
        const Text(
          'PRIVATE MIXNET',
          style: TextStyle(
            color: Np4Colors.accent,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.5,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'NP4 匿名聊天',
          style: TextStyle(
            color: Np4Colors.textPrimary,
            fontSize: compact ? 28 : 34,
            fontWeight: FontWeight.w700,
            height: 1.18,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          '消息经洋葱路由与批量混洗，网络只看得到等长密文，看不到你在和谁说话。',
          style: TextStyle(
            color: Np4Colors.textMuted,
            fontSize: 14.5,
            height: 1.65,
          ),
        ),
        if (!compact) ...[
          const SizedBox(height: 28),
          const _TrustFact(
            icon: Icons.crop_square_rounded,
            text: '定长 4096B cell · 链路包长恒定',
          ),
          const SizedBox(height: 12),
          const _TrustFact(
            icon: Icons.layers_outlined,
            text: '逐跳洋葱加密 · 归属可验证',
          ),
          const SizedBox(height: 12),
          const _TrustFact(
            icon: Icons.shuffle_rounded,
            text: '批量混洗 · 隐藏通信关系',
          ),
          const SizedBox(height: 30),
          const _LocalNote(),
        ],
      ],
    );
  }

  Widget _connectCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
      decoration: BoxDecoration(
        color: Np4Colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Np4Colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  '连接到网络',
                  style: TextStyle(
                    color: Np4Colors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: Np4Colors.accentContainer,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                      color: Np4Colors.accent.withValues(alpha: 0.22)),
                ),
                child: const Text(
                  '身份仅存本机',
                  style: TextStyle(
                    color: Np4Colors.accent,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const _FieldLabel('Bootstrap 节点'),
          TextField(
            key: const Key('bootstrap-field'),
            controller: _bootstrapCtrl,
            enabled: !_connecting,
            style: const TextStyle(fontSize: 13, color: Np4Colors.textPrimary),
            decoration: const InputDecoration(
              hintText: '/ip4/203.0.113.7/tcp/4000/p2p/12D3KooW...',
              prefixIcon: Icon(Icons.hub_outlined,
                  size: 19, color: Np4Colors.textFaint),
              prefixIconConstraints:
                  BoxConstraints(minWidth: 40, minHeight: 20),
            ),
          ),
          const SizedBox(height: 7),
          const Padding(
            padding: EdgeInsets.only(left: 3),
            child: Text(
              '填写服务器 ./bootstrap start 输出的地址；云服务器请使用公网 IP',
              style: TextStyle(color: Np4Colors.textFaint, fontSize: 11.5),
            ),
          ),
          const SizedBox(height: 18),
          const _FieldLabel('洋葱跳数'),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                width: 92,
                child: TextField(
                  key: const Key('hops-field'),
                  controller: _hopsCtrl,
                  enabled: !_connecting,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: Np4Colors.textPrimary, fontSize: 13),
                  decoration: const InputDecoration(
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  '单服务器保持 1；多中继可选 2–3',
                  style: TextStyle(color: Np4Colors.textFaint, fontSize: 11.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          FilledButton(
            key: const Key('connect-button'),
            onPressed: _connecting ? null : _connect,
            child: _connecting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Np4Colors.onAccent),
                  )
                : const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('进入匿名网络'),
                      SizedBox(width: 8),
                      Icon(Icons.arrow_forward_rounded, size: 18),
                    ],
                  ),
          ),
          if (_status.isNotEmpty) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                const SizedBox(
                  width: 13,
                  height: 13,
                  child: CircularProgressIndicator(
                      strokeWidth: 1.8, color: Np4Colors.accent),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    _status,
                    style: const TextStyle(
                        color: Np4Colors.textMuted, fontSize: 12),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _TrustFact extends StatelessWidget {
  const _TrustFact({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 17, color: Np4Colors.accent),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(color: Np4Colors.textMuted, fontSize: 13),
          ),
        ),
      ],
    );
  }
}

class _LocalNote extends StatelessWidget {
  const _LocalNote();

  @override
  Widget build(BuildContext context) {
    return const Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.lock_outline_rounded, size: 13, color: Np4Colors.textFaint),
        SizedBox(width: 6),
        Flexible(
          child: Text(
            '身份密钥只保存在本机 · 对方离线时消息会丢失',
            style: TextStyle(color: Np4Colors.textFaint, fontSize: 11.5),
          ),
        ),
      ],
    );
  }
}

/// Small section label above each field.
class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 3, bottom: 7),
      child: Text(
        text,
        style: const TextStyle(
          color: Np4Colors.textMuted,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
