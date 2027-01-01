import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../database/database.dart';
import '../../database/sqlite_errors.dart';
import '../../database/state/database_providers.dart';
import '../../library/state/scan/album_grouping_settings.dart';
import '../../library/state/scan/read_rules_settings.dart';
import '../../platform/state/settings_providers.dart';
import '../data/import/import_pending.dart';
import '../data/import/restore_retry.dart';
import 'backup_export_provider.dart' show backupLimitsProvider;
import 'backup_work_provider.dart';

final _log = Logger('backup.pending');

/// How many lines of imported files wait for their song or source.
final backupPendingCountProvider = StreamProvider<int>(
  (ref) => pendingCount(ref.watch(appDatabaseProvider)).watchSingle(),
  // A failed read hides the row; no timer tries again.
  retry: (_, _) => null,
);

/// Forgets every waiting line.
final dropBackupPendingProvider = Provider<Future<void> Function()>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return () async {
    await dropPending(db);
  };
});

/// How long the sources must be quiet before a retry.
final backupRetryDelayProvider = Provider((_) => const Duration(seconds: 2));

/// The sources and their folders as a retry sees them, each state once. The
/// values, not the tables: a cloud sync writes its cursor to `source_mounts`
/// after every page.
Stream<String> sourceStates(AppDatabase db) => db
    .customSelect(
      'SELECT s.id, s.deleted_at, m.enabled, m.last_scan_at '
      'FROM sources AS s LEFT JOIN source_mounts AS m ON m.source_id = s.id '
      'ORDER BY s.id',
      readsFrom: {db.sources, db.sourceMounts},
    )
    .watch()
    .map((rows) => rows.map((row) => row.data.values.join(',')).join(';'))
    .distinct();

/// Writes the waiting lines when a source is added, removed or turned on or
/// off, or a scan reaches its end, and once at start.
final backupRetryProvider = Provider<void>((ref) {
  final db = ref.watch(appDatabaseProvider);
  Timer? timer;
  var owed = false;

  Future<void> run() async {
    final work = ref.read(backupWorkProvider.notifier);
    // Never over an export or an import: after it.
    if (!work.take(BackupWork.retry)) {
      owed = true;
      return;
    }
    owed = false;
    try {
      await retryPending(
        db,
        settings: ref.read(settingsStoreProvider),
        readRules: ref.read(currentReadRulesProvider),
        grouping: ref.read(currentAlbumGroupingProvider),
        androidStorage: Platform.isAndroid,
        regroup: (titles) =>
            ref.read(albumGroupingRunnerProvider).run(baseTitleKeys: titles),
        limits: ref.read(backupLimitsProvider),
      );
    } on Object catch (e, stack) {
      // Never the error itself: a database error quotes what it was writing.
      _log.warning(
        'retry failed: ${e.runtimeType} '
        '${unwrapSqliteException(e)?.extendedResultCode}',
        null,
        stack,
      );
    } finally {
      work.release();
    }
  }

  final delay = ref.watch(backupRetryDelayProvider);
  void later() {
    timer?.cancel();
    timer = Timer(delay, () => unawaited(run()));
  }

  final changes = sourceStates(db).listen((_) => later());
  ref.listen(backupWorkProvider, (_, next) {
    // On the timer: not while the provider is still notifying.
    if (next == null && owed) later();
  });
  ref.onDispose(() {
    timer?.cancel();
    unawaited(changes.cancel());
  });
});
