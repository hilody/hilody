import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../app_database.dart';

/// Overridden by `runKanaru` with the opened database (tests: in-memory).
final appDatabaseProvider = Provider<AppDatabase>(
  (ref) => throw UnimplementedError('appDatabaseProvider must be overridden'),
);

final _log = Logger('database.wal');

/// Moves the `-wal` log into the main database file. Called at the end of
/// every app flush (Android `hidden` / `paused`, Linux window close), after
/// the other flush work has written its rows. A failure (a locked file, no
/// database in a test container) is logged and never reaches the caller.
Future<void> checkpointWalOnFlush(ProviderContainer container) async {
  try {
    final result = await container.read(appDatabaseProvider).checkpointWal();
    if (result != null && result.busy) {
      _log.fine('wal checkpoint was busy; the rest waits for the next one');
    }
  } on Object catch (error, stack) {
    _log.warning('wal checkpoint failed', error, stack);
  }
}
