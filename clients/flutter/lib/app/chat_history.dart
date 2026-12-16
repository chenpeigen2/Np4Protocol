import 'dart:convert';
import 'dart:io';

/// Chat history persistence: JSONL next to the identity file
/// (<identity>.chatlog, last [limit] entries). Plaintext by design —
/// anyone with filesystem access to the identity already owns this
/// identity's messages; deleting the file erases the history.
class ChatHistory {
  ChatHistory(this.path);

  static const limit = 500;
  final String path;

  /// Loads the persisted conversation (oldest first). Torn tail lines are
  /// skipped; missing file → empty list. Older builds appended a duplicate
  /// entry when a delivery ack arrived; collapse those by msg_id and keep the
  /// delivered state.
  List<Map<String, dynamic>> load() {
    try {
      final file = File(path);
      if (!file.existsSync()) return const [];
      final entries = <Map<String, dynamic>>[];
      final byMsgId = <String, int>{};
      for (final line in file.readAsLinesSync()) {
        if (line.trim().isEmpty) continue;
        try {
          final entry = jsonDecode(line) as Map<String, dynamic>;
          final msgId = entry['msg_id'];
          if (msgId is String && msgId.isNotEmpty) {
            final existing = byMsgId[msgId];
            if (existing != null) {
              final wasDelivered = entries[existing]['delivered'] == true;
              final nowDelivered = entry['delivered'] == true;
              entries[existing] = {
                ...entries[existing],
                ...entry,
                'delivered': wasDelivered || nowDelivered,
              };
              continue;
            }
            byMsgId[msgId] = entries.length;
          }
          entries.add(entry);
        } on FormatException {
          continue; // torn tail line: skip, next write rewrites cleanly
        }
      }
      return entries.length > 200
          ? entries.sublist(entries.length - 200)
          : entries;
    } catch (e) {
      // Storage errors must never block the UI; start with empty history.
      return const [];
    }
  }

  /// Updates the existing entry instead of appending a duplicate message.
  void markDelivered(String msgId) {
    if (msgId.isEmpty) return;
    try {
      final file = File(path);
      if (!file.existsSync()) return;
      final entries = <Map<String, dynamic>>[];
      var changed = false;
      for (final line in file.readAsLinesSync()) {
        if (line.trim().isEmpty) continue;
        try {
          final entry = jsonDecode(line) as Map<String, dynamic>;
          if (entry['msg_id'] == msgId && entry['delivered'] != true) {
            entry['delivered'] = true;
            changed = true;
          }
          entries.add(entry);
        } on FormatException {
          continue;
        }
      }
      if (!changed) return;
      file.writeAsStringSync(
        '${entries.map(jsonEncode).join('\n')}\n',
        mode: FileMode.write,
        encoding: utf8,
      );
    } catch (e) {
      // History write failures are non-fatal.
    }
  }

  /// Deletes the persisted conversation file.
  void clear() {
    try {
      final file = File(path);
      if (file.existsSync()) file.deleteSync();
    } catch (e) {
      // History deletion failures are non-fatal.
    }
  }

  /// Appends one entry, trimming the file to the most recent [limit].
  void append(Map<String, dynamic> entry) {
    try {
      final file = File(path);
      final lines = file.existsSync() ? file.readAsLinesSync() : <String>[];
      lines.add(jsonEncode(entry));
      final trimmed =
          lines.length > limit ? lines.sublist(lines.length - limit) : lines;
      file.writeAsStringSync(
        '${trimmed.join('\n')}\n',
        mode: FileMode.write,
        encoding: utf8,
      );
    } catch (e) {
      // History write failures are non-fatal: log-free fallback is to keep
      // chatting (the in-memory list is untouched).
    }
  }
}
