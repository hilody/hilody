import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What writes or reads the whole database for a backup right now.
enum BackupWork { export, import }

/// At most one export or import of the app at a time; null when neither runs.
final backupWorkProvider = NotifierProvider<BackupWorkNotifier, BackupWork?>(
  BackupWorkNotifier.new,
);

class BackupWorkNotifier extends Notifier<BackupWork?> {
  @override
  BackupWork? build() => null;

  /// False when something else holds it.
  bool take(BackupWork work) {
    if (state != null) return false;
    state = work;
    return true;
  }

  void release() {
    if (ref.mounted) state = null;
  }
}
