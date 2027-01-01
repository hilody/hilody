import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What writes or reads the whole database for a backup right now. [retry] is
/// the app writing waiting lines on its own.
enum BackupWork { export, import, retry }

/// At most one of these at a time; null when none runs.
final backupWorkProvider = NotifierProvider<BackupWorkNotifier, BackupWork?>(
  BackupWorkNotifier.new,
);

class BackupWorkNotifier extends Notifier<BackupWork?> {
  Completer<void>? _retry;

  @override
  BackupWork? build() => null;

  /// Completes when the running retry ends; null when none runs. An export or
  /// import the user asked for waits for it instead of doing nothing.
  Future<void>? get retrying => _retry?.future;

  /// False when something else holds it.
  bool take(BackupWork work) {
    if (state != null) return false;
    if (work == BackupWork.retry) _retry = Completer<void>();
    state = work;
    return true;
  }

  void release() {
    final retry = _retry;
    _retry = null;
    if (ref.mounted) state = null;
    retry?.complete();
  }
}
