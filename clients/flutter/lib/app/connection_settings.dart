import 'dart:convert';
import 'dart:io';

/// Last successfully validated bootstrap configuration.
class SavedConnection {
  const SavedConnection({required this.bootstrap, required this.hops});

  final String bootstrap;
  final int hops;
}

/// Small JSON settings file next to the identity (app support directory).
/// Invalid or missing files are ignored so a bad file never blocks startup.
class ConnectionSettings {
  ConnectionSettings(this.path);

  final String path;

  SavedConnection? load() {
    try {
      final file = File(path);
      if (!file.existsSync()) return null;
      final raw = jsonDecode(file.readAsStringSync());
      if (raw is! Map<String, dynamic>) return null;
      final bootstrap = raw['bootstrap'];
      final hops = raw['hops'];
      if (bootstrap is! String || bootstrap.trim().isEmpty) return null;
      if (hops is! int || hops < 1 || hops > 25) return null;
      return SavedConnection(bootstrap: bootstrap, hops: hops);
    } catch (_) {
      return null;
    }
  }

  void save({required String bootstrap, required int hops}) {
    final addr = bootstrap.trim();
    if (addr.isEmpty || hops < 1 || hops > 25) return;
    try {
      final file = File(path);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(jsonEncode({'bootstrap': addr, 'hops': hops}));
    } catch (_) {
      // Saving preferences is best-effort and must never block connecting.
    }
  }
}
