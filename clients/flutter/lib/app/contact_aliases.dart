import 'dart:convert';
import 'dart:io';

/// Local-only contact nicknames keyed by full peer ID. Stored next to the
/// identity (<identity>.aliases.json); peer IDs remain the wire identity and
/// are always used for sending.
class ContactAliases {
  ContactAliases(this.path);

  static const limit = 500;
  static const maxLength = 32;
  final String path;

  static String sanitize(String raw) {
    final collapsed = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    final runes = collapsed.runes.toList();
    if (runes.length <= maxLength) return collapsed;
    return String.fromCharCodes(runes.take(maxLength));
  }

  Map<String, String> load() {
    try {
      final file = File(path);
      if (!file.existsSync()) return {};
      final raw = jsonDecode(file.readAsStringSync());
      if (raw is! Map) return {};
      final out = <String, String>{};
      for (final entry in raw.entries) {
        if (entry.key is! String || entry.value is! String) continue;
        final alias = sanitize(entry.value as String);
        if (alias.isEmpty) continue;
        out[entry.key as String] = alias;
        if (out.length >= limit) break;
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  void save(Map<String, String> aliases) {
    try {
      final clean = <String, String>{};
      for (final entry in aliases.entries) {
        final alias = sanitize(entry.value);
        if (entry.key.isEmpty || alias.isEmpty) continue;
        clean[entry.key] = alias;
        if (clean.length >= limit) break;
      }
      final file = File(path);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(jsonEncode(clean));
    } catch (_) {
      // Alias persistence is best-effort and must never block chatting.
    }
  }
}
