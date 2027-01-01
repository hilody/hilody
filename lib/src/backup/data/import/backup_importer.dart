import 'dart:async';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:drift/drift.dart' show TableUpdate;
import 'package:logging/logging.dart';

import '../../../database/database.dart';
import '../../../database/sqlite_errors.dart';
import '../../../library/data/scan/album_resolve_pass.dart';
import '../../../library/domain/scan/album_grouping.dart';
import '../../../library/domain/scan/read_rules.dart';
import '../../../platform/domain/settings_store.dart';
import '../../domain/backup_format.dart';
import '../../domain/backup_import.dart';
import '../backup_file_reader.dart';
import 'import_apply.dart';
import 'import_matching.dart';
import 'import_pending.dart';
import 'import_plays.dart';
import 'import_session.dart';
import 'import_tag_edits.dart';
import 'import_tables.dart';

final _log = Logger('backup.import');

/// Imports the file [reader] reads: sources, songs, Library, playlists,
/// Favorites, saved items, history, what was set per song and the excluded and
/// cloud folders. Other parts are passed over.
///
/// Everything but the history is one transaction. The history follows, one
/// transaction per batch: a large one would hold the only connection too long.
/// Importing the same file again adds nothing twice.
///
/// A line whose song or source is not here waits in `restore_pending`, written
/// in the same transaction as the rest of its batch; `retryPending` reads it.
///
/// Never throws. One import at a time: the caller sees to that.
///
/// [androidStorage] ignores letter case in paths, as Android's shared storage
/// does. [revive] brings back rows the user removed: true when the user asked
/// for this import.
///
/// [regroup] groups the albums of these title keys again after the edits are
/// committed; the app hands over its one runner, which a scan uses too.
///
/// [cloudFolders] false leaves the cloud folders of the file out, waiting ones
/// too: they go with its settings, which the user turned down.
Future<BackupImportResult> importBackup(
  AppDatabase db,
  BackupFileReader reader, {
  required SettingsStore settings,
  required LibraryReadRules readRules,
  required AlbumGrouping grouping,
  required bool androidStorage,
  required Future<void> Function(Set<String> titles) regroup,
  bool revive = true,
  bool cloudFolders = true,
}) async {
  final session = ImportSession(
    db,
    settings: settings,
    readRules: readRules,
    grouping: grouping,
    androidStorage: androidStorage,
    regroup: regroup,
    revive: revive,
    takeCloudFolders: cloudFolders,
    now: clock.now().millisecondsSinceEpoch,
  );
  final batches = StreamIterator(reader.batches());
  var committed = false;
  var plays = 0;
  var unmatchedPlays = 0;
  var droppedPlays = 0;
  final library = clock.stopwatch();
  final after = clock.stopwatch();
  var slowestPlays = 0;

  BackupImportResult result(
    BackupImportStatus status, [
    BackupException? error,
  ]) => BackupImportResult(
    status,
    counts: BackupImportCounts(
      sources: session.sources,
      songs: session.songs,
      libraryTracks: session.libraryTracks,
      playlists: session.playlists,
      playlistEntries: session.playlistEntries,
      favorites: session.favorites,
      savedItems: session.savedItems,
      savedItemTracks: session.savedItemTracks,
      plays: plays,
      songSettings: session.songSettings,
      excludedFolders: session.excludedFolders,
      cloudFolders: session.cloudFolders,
    ),
    unmatched: session.unmatched + unmatchedPlays + droppedPlays,
    invalid: session.invalid,
    waiting: session.waiting,
    error: error,
    ms: (
      library: library.elapsedMilliseconds,
      slowestPlays: slowestPlays,
      after: after.elapsedMilliseconds,
    ),
  );

  try {
    // The first batch comes after the whole file was opened and its pictures
    // unpacked: not while holding the only connection.
    var more = await batches.moveNext();
    library.start();
    await db.transaction(() async {
      await createImportTables(session);
      await loadDeviceSongs(session);
      while (more && batches.current.part != BackupPart.plays) {
        await applyBatch(session, batches.current.part, batches.current.json);
        more = await batches.moveNext();
      }
      // A file may end with its songs.
      await resolveClaims(session);
      await albumResolvePass(
        db,
        grouping: grouping,
        baseTitleKeys: session.albumTitles,
      );
      db.notifyUpdates({
        for (final table in importedTables) TableUpdate(table),
      });
    });
    library.stop();
    committed = true;
    after.start();
    await regroupEdited(session);
    while (more) {
      final batch = batches.current.json;
      final one = clock.stopwatch()..start();
      final done = await runPlayStatsBulk(db, () async {
        final done = await importPlays(session, batch);
        await settle(session, BackupPart.plays, batch);
        return done;
      });
      slowestPlays = max(slowestPlays, one.elapsedMilliseconds);
      plays += done.plays;
      unmatchedPlays += done.unmatched;
      droppedPlays += done.dropped;
      more = await batches.moveNext();
    }
    await prunePending(db);
    // Importing again creates the songs again and writes their plays.
    if (droppedPlays > 0) return result(BackupImportStatus.partial);
    final done = result(BackupImportStatus.done);
    return done.counts.total == 0
        ? result(BackupImportStatus.nothingNew)
        : done;
  } on Object catch (e, stack) {
    // Never the error itself: a database error quotes what it was writing.
    _log.warning(
      'import failed: ${e.runtimeType} '
      '${unwrapSqliteException(e)?.extendedResultCode}',
      null,
      stack,
    );
    final cause = e is BackupException ? e : null;
    return committed
        ? result(BackupImportStatus.partial, cause)
        // Rolled back: the counts of the transaction are of nothing.
        : BackupImportResult(BackupImportStatus.failed, error: cause);
  } finally {
    // Also when the history failed: the lines of the library part wait.
    db.notifyUpdates({const TableUpdate('restore_pending')});
    await batches.cancel();
    try {
      await dropImportTables(session);
    } on Object catch (e) {
      // The next import drops them first.
      _log.warning('import tables not dropped: ${e.runtimeType}');
    }
  }
}
