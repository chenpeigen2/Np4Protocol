import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:np4_client/app/chat_history.dart';

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('np4-chat-history-');
  });

  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  test('delivery ack updates the existing history entry instead of duplicating',
      () {
    final history = ChatHistory('${tmp.path}/id.chatlog');
    history.append({
      'mine': true,
      'sender': 'me',
      'verified': false,
      'delivered': false,
      'content': 'hello',
      'ts': '2026-01-01T12:00:00.000',
      'msg_id': 'msg-1',
    });

    history.markDelivered('msg-1');

    final entries = history.load();
    expect(entries, hasLength(1));
    expect(entries.single['content'], 'hello');
    expect(entries.single['delivered'], isTrue);
  });

  test('load collapses duplicate entries persisted by the old ack bug', () {
    final file = File('${tmp.path}/id.chatlog');
    final lines = [
      '{"mine":true,"content":"hello","msg_id":"m1","delivered":false}',
      '{"mine":true,"content":"hello","msg_id":"m1","delivered":true}',
    ];
    file.writeAsStringSync('${lines.join('\n')}\n');

    final entries = ChatHistory(file.path).load();

    expect(entries, hasLength(1));
    expect(entries.single['delivered'], isTrue);
  });

  test('clear removes the persisted history file', () {
    final file = File('${tmp.path}/id.chatlog');
    final history = ChatHistory(file.path);
    history.append({
      'mine': true,
      'content': 'hello',
      'ts': '2026-01-01T12:00:00.000',
      'msg_id': 'm1',
    });
    expect(file.existsSync(), isTrue);

    history.clear();

    expect(file.existsSync(), isFalse);
    expect(history.load(), isEmpty);
  });

  test('markDelivered ignores unknown msg ids', () {
    final history = ChatHistory('${tmp.path}/id.chatlog');
    history.append({
      'mine': true,
      'sender': 'me',
      'verified': false,
      'delivered': false,
      'content': 'hello',
      'ts': '2026-01-01T12:00:00.000',
      'msg_id': 'msg-1',
    });

    history.markDelivered('other');

    final entries = history.load();
    expect(entries, hasLength(1));
    expect(entries.single['delivered'], isFalse);
  });
}
