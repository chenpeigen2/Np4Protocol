import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:np4_client/app/connection_settings.dart';

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('np4-connection-settings-');
  });

  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  test('saves and restores the last successful connection', () {
    final settings = ConnectionSettings('${tmp.path}/connection.json');
    settings.save(
      bootstrap: '/ip4/127.0.0.1/tcp/4000/p2p/12D3KooWtest',
      hops: 2,
    );

    final restored = settings.load();
    expect(restored, isNotNull);
    expect(restored!.bootstrap, '/ip4/127.0.0.1/tcp/4000/p2p/12D3KooWtest');
    expect(restored.hops, 2);
  });

  test('malformed or invalid settings are ignored', () {
    final file = File('${tmp.path}/connection.json');
    file.writeAsStringSync('{not json');
    expect(ConnectionSettings(file.path).load(), isNull);

    file.writeAsStringSync(
      '{"bootstrap":"/ip4/127.0.0.1/tcp/4000/p2p/x","hops":0}',
    );
    expect(ConnectionSettings(file.path).load(), isNull);

    file.writeAsStringSync('{"bootstrap":"","hops":1}');
    expect(ConnectionSettings(file.path).load(), isNull);
  });
}
