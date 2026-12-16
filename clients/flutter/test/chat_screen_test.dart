import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:np4_client/app/chat_history.dart';
import 'package:np4_client/app/chat_screen.dart';
import 'package:np4_client/app/theme.dart';
import 'package:np4_client/bridge/np4_bridge.dart';

class _AckTransport implements Np4Transport {
  _AckTransport({this.failSend = false});

  final bool failSend;
  final eventsController = StreamController<Np4Incoming>.broadcast(sync: true);

  @override
  Future<Np4NodeInfo> create(Np4Config config) async => Np4NodeInfo(
        handle: 1,
        peerId: 'SELF_PEER',
        addrs: const ['/ip4/127.0.0.1/tcp/4000'],
      );

  @override
  Future<Map<String, dynamic>> call(
      int handle, String method, Map<String, dynamic> args) async {
    switch (method) {
      case 'list_peers':
        return {
          'peers': [
            {'peer_id': 'PEER_1', 'addrs': [], 'is_relay': false},
            {'peer_id': 'RELAY_1', 'addrs': [], 'is_relay': true},
          ],
        };
      case 'send':
        if (failSend) throw Np4BridgeException('网络不可达');
        return {'msg_id': 'msg-1'};
      default:
        return {};
    }
  }

  @override
  Future<void> stop(int handle) async {}

  @override
  Stream<Np4Incoming> get events => eventsController.stream;

  @override
  Future<void> dispose() async {
    if (!eventsController.isClosed) await eventsController.close();
  }
}

void main() {
  testWidgets('delivery ack flips bubble state and updates history in place',
      (tester) async {
    final tmp = Directory.systemTemp.createTempSync('np4-chat-screen-');
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
    final historyPath = '${tmp.path}/id.chatlog';
    final transport = _AckTransport();
    final client = await tester.runAsync(() => Np4Client.connect(
          const Np4Config(
            identityPath: '/tmp/id',
            bootstrap: '/ip4/127.0.0.1/tcp/4000/p2p/x',
          ),
          transport: transport,
        ));
    addTearDown(() {
      if (!transport.eventsController.isClosed) {
        transport.eventsController.close();
      }
    });

    await tester.pumpWidget(MaterialApp(
      theme: buildNp4Theme(),
      home: ChatScreen(
        client: client!,
        bootstrap: '/ip4/127.0.0.1/tcp/4000/p2p/x',
        historyPath: historyPath,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('联系人 1 · 中继 1'), findsOneWidget);

    await tester.tap(find.text('选择在线联系人'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PEER_1'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'hello');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(find.text('已进入队列'), findsOneWidget);
    expect(ChatHistory(historyPath).load(), hasLength(1));

    await tester.runAsync(() async {
      transport.eventsController.add(Np4Incoming(
        sender: 'PEER_1',
        content: 'msg-1',
        verified: true,
        isAck: true,
      ));
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pump();
    await tester.pump();

    expect(find.text('已送达'), findsOneWidget);
    final entries = ChatHistory(historyPath).load();
    expect(entries, hasLength(1));
    expect(entries.single['delivered'], isTrue);

    // Dispose the screen so its periodic peer-refresh timer is cancelled.
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('send failure is shown inline and clears when editing',
      (tester) async {
    final transport = _AckTransport(failSend: true);
    final client = await tester.runAsync(() => Np4Client.connect(
          const Np4Config(
            identityPath: '/tmp/id',
            bootstrap: '/ip4/127.0.0.1/tcp/4000/p2p/x',
          ),
          transport: transport,
        ));

    await tester.pumpWidget(MaterialApp(
      theme: buildNp4Theme(),
      home: ChatScreen(
        client: client!,
        bootstrap: '/ip4/127.0.0.1/tcp/4000/p2p/x',
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.text('选择在线联系人'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PEER_1'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'hello');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(find.textContaining('发送失败：'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'hello');

    await tester.enterText(find.byType(TextField), 'hello again');
    await tester.pump();
    expect(find.textContaining('发送失败：'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('contact alias labels the picker and selected destination',
      (tester) async {
    final tmp = Directory.systemTemp.createTempSync('np4-chat-alias-');
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
    final aliasPath = '${tmp.path}/id.aliases.json';
    File(aliasPath).writeAsStringSync('{"PEER_1":"Alice"}');
    final transport = _AckTransport();
    final client = await tester.runAsync(() => Np4Client.connect(
          const Np4Config(
            identityPath: '/tmp/id',
            bootstrap: '/ip4/127.0.0.1/tcp/4000/p2p/x',
          ),
          transport: transport,
        ));

    await tester.pumpWidget(MaterialApp(
      theme: buildNp4Theme(),
      home: ChatScreen(
        client: client!,
        bootstrap: '/ip4/127.0.0.1/tcp/4000/p2p/x',
        aliasesPath: aliasPath,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.text('选择在线联系人'));
    await tester.pumpAndSettle();
    expect(find.text('Alice'), findsOneWidget);
    await tester.tap(find.text('Alice'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Alice'), findsWidgets);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('clear history menu asks for confirmation then empties chat',
      (tester) async {
    final tmp = Directory.systemTemp.createTempSync('np4-chat-clear-');
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
    final historyPath = '${tmp.path}/id.chatlog';
    final history = ChatHistory(historyPath);
    history.append({
      'mine': false,
      'sender': 'anonymous',
      'verified': false,
      'content': '旧消息',
      'ts': '2025-12-30T10:00:00.000',
    });
    final transport = _AckTransport();
    final client = await tester.runAsync(() => Np4Client.connect(
          const Np4Config(
            identityPath: '/tmp/id',
            bootstrap: '/ip4/127.0.0.1/tcp/4000/p2p/x',
          ),
          transport: transport,
        ));

    await tester.pumpWidget(MaterialApp(
      theme: buildNp4Theme(),
      home: ChatScreen(
        client: client!,
        bootstrap: '/ip4/127.0.0.1/tcp/4000/p2p/x',
        historyPath: historyPath,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('旧消息'), findsOneWidget);

    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清空聊天记录'));
    await tester.pumpAndSettle();
    expect(find.text('清空聊天记录？'), findsOneWidget);
    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();

    expect(find.text('旧消息'), findsNothing);
    expect(find.text('开始一段匿名对话'), findsOneWidget);
    expect(File(historyPath).existsSync(), isFalse);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('history renders date dividers between different days',
      (tester) async {
    final tmp = Directory.systemTemp.createTempSync('np4-chat-dates-');
    addTearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
    final historyPath = '${tmp.path}/id.chatlog';
    final history = ChatHistory(historyPath);
    history.append({
      'mine': false,
      'sender': 'anonymous',
      'verified': false,
      'content': 'first day',
      'ts': '2019-01-02T10:15:00.000',
    });
    history.append({
      'mine': false,
      'sender': 'anonymous',
      'verified': false,
      'content': 'second day',
      'ts': '2019-01-03T11:30:00.000',
    });
    final transport = _AckTransport();
    final client = await tester.runAsync(() => Np4Client.connect(
          const Np4Config(
            identityPath: '/tmp/id',
            bootstrap: '/ip4/127.0.0.1/tcp/4000/p2p/x',
          ),
          transport: transport,
        ));

    await tester.pumpWidget(MaterialApp(
      theme: buildNp4Theme(),
      home: ChatScreen(
        client: client!,
        bootstrap: '/ip4/127.0.0.1/tcp/4000/p2p/x',
        historyPath: historyPath,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('2019年1月2日'), findsOneWidget);
    expect(find.text('2019年1月3日'), findsOneWidget);
    expect(find.text('10:15'), findsOneWidget);
    expect(find.text('11:30'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
