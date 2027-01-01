import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../database/sqlite_errors.dart';
import '../../database/state/database_providers.dart';
import '../../library/state/scan/album_grouping_settings.dart';
import '../../library/state/scan/read_rules_settings.dart';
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
const backupRetryDelay = Duration(seconds: 2);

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
        readRules: ref.read(currentReadRulesProvider),
        grouping: ref.read(currentAlbumGroupingProvider),
        androidStorage: Platform.isAndroid,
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

  // The values, not the tables: a cloud sync writes its cursor to
  // `source_mounts` after every page.
  final changes = db
      .customSelect(
        'SELECT s.id, s.deleted_at, m.enabled, m.last_scan_at '
        'FROM sources AS s LEFT JOIN source_mounts AS m ON m.source_id = s.id '
        'ORDER BY s.id',
        readsFrom: {db.sources, db.sourceMounts},
      )
      .watch()
      .map((rows) => rows.map((row) => row.data.values.join(',')).join(';'))
      .distinct()
      .listen((_) {
        timer?.cancel();
        timer = Timer(backupRetryDelay, () => unawaited(run()));
      });
  ref.listen(backupWorkProvider, (_, next) {
    if (next == null && owed) {
      // Not while the provider is still notifying.
      timer?.cancel();
      timer = Timer(backupRetryDelay, () => unawaited(run()));
    }
  });
  ref.onDispose(() {
    timer?.cancel();
    unawaited(changes.cancel());
  });
});
