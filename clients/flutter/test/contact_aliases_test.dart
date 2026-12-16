import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:np4_client/app/contact_aliases.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('np4-aliases-'));
  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  test('saves, sanitizes and restores contact aliases', () {
    final store = ContactAliases('${tmp.path}/id.aliases.json');
    expect(store.load(), isEmpty);

    store.save({
      'peer-a': '  家人   群  ',
      'peer-b': '',
      'peer-c': 'A' * 60,
    });
    final loaded = ContactAliases('${tmp.path}/id.aliases.json').load();
    expect(loaded['peer-a'], '家人 群');
    expect(loaded.containsKey('peer-b'), isFalse);
    expect(loaded['peer-c']!.runes.length, 32);
  });

  test('malformed alias file is ignored', () {
    final file = File('${tmp.path}/id.aliases.json');
    file.writeAsStringSync('{broken');
    expect(ContactAliases(file.path).load(), isEmpty);
  });
}
