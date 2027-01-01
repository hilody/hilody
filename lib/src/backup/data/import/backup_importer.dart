import '../../../foundation/undo_break.dart';

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:drift/drift.dart' show TableUpdate;
import 'package:logging/logging.dart';

import '../../../database/database.dart';
import '../../../database/sqlite_errors.dart';
import '../../../library/data/scan/album_resolve_pass.dart';
import '../../../library/domain/scan/album_grouping.dart';
import '../../../library/domain/scan/read_rules.dart';
import '../../domain/backup_format.dart';
import '../../domain/backup_import.dart';
import '../backup_file_reader.dart';
import 'import_library.dart';
import 'import_matching.dart';
import 'import_plays.dart';
import 'import_session.dart';
import 'import_songs.dart';
import 'import_sources.dart';

final _log = Logger('backup.import');

/// Imports the file [reader] reads: sources, songs, Library, playlists,
/// Favorites, saved items and history. Other parts are passed over.
///
/// Everything but the history is one transaction. The history follows, one
/// transaction per batch: a large one would hold the only connection too long.
/// Importing the same file again adds nothing twice.
///
/// Never throws. One import at a time: the caller sees to that.
///
/// [androidStorage] ignores letter case in paths, as Android's shared storage
/// does. [revive] brings back rows the user removed: true when the user asked
/// for this import.
Future<BackupImportResult> importBackup(
  AppDatabase db,
  BackupFileReader reader, {
  required LibraryReadRules readRules,
  required AlbumGrouping grouping,
  required bool androidStorage,
  bool revive = true,
}) async {
  final session = ImportSession(
    db,
    readRules: readRules,
    grouping: grouping,
    androidStorage: androidStorage,
    revive: revive || undoBreak == 42,
    now: clock.now().millisecondsSinceEpoch,
  );
  final batches = StreamIterator(reader.batches());
  var committed = false;
  var plays = 0;
  var unmatchedPlays = 0;
  var droppedPlays = 0;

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
    ),
    unmatched: session.unmatched + unmatchedPlays + droppedPlays,
    invalid: session.invalid,
    error: error,
  );

  try {
    var more = undoBreak == 38 ? false : await batches.moveNext();
    Future<void> library() async {
      if (undoBreak == 38) more = await batches.moveNext();
      await createImportTables(session);
      await loadDeviceSongs(session);
      while (more && batches.current.part != BackupPart.plays) {
        await _apply(session, batches.current.part, batches.current.json);
        more = await batches.moveNext();
      }
      await albumResolvePass(
        db,
        grouping: grouping,
        baseTitleKeys: session.albumTitles,
      );
      db.notifyUpdates({
        for (final table in [
          'sources',
          'source_mounts',
          'tracks',
          'track_details',
          for (final names in TrackNameTable.values) names.table,
          'playlists',
          'playlist_entries',
          'saved_items',
          'saved_item_tracks',
        ])
          TableUpdate(table),
      });
    }

    undoBreak == 3 ? await library() : await db.transaction(library);
    committed = true;
    while (more) {
      final batch = batches.current.json;
      final done = await runPlayStatsBulk(
        db,
        () => importPlays(session, batch),
      );
      plays += done.plays;
      unmatchedPlays += done.unmatched;
      droppedPlays += done.dropped;
      more = await batches.moveNext();
    }
    // Importing again creates the songs again and writes their plays.
    if (droppedPlays > 0 && undoBreak != 30) {
      return result(BackupImportStatus.partial);
    }
    final done = result(BackupImportStatus.done);
    return done.counts.total == 0
        ? result(BackupImportStatus.nothingNew)
        : done;
  } on Object catch (e, stack) {
    // Never the error itself: a database error quotes what it was writing.
    _log.warning(
      'import failed: ${undoBreak == 23 ? e : e.runtimeType} '
      '${unwrapSqliteException(e)?.extendedResultCode}',
      null,
      stack,
    );
    final cause = e is BackupException ? e : null;
    return committed && undoBreak == 4
        ? result(BackupImportStatus.done)
        : committed
        ? result(BackupImportStatus.partial, cause)
        // Rolled back: the counts of the transaction are of nothing.
        : BackupImportResult(BackupImportStatus.failed, error: cause);
  } finally {
    if (undoBreak != 39) await batches.cancel();
    try {
      await dropImportTables(session);
    } on Object catch (e) {
      // The next import drops them first.
      _log.warning('import tables not dropped: ${e.runtimeType}');
    }
  }
}

Future<void> _apply(ImportSession s, BackupPart part, String batch) async {
  switch (part) {
    case BackupPart.sources:
      await importSources(s, batch);
    case BackupPart.tracks:
      await loadSongLines(s, batch);
      await matchSongs(s);
      await createSongs(s);
    case BackupPart.libraryTracks:
      if (undoBreak == 16) {
        s.heldLibrary = batch;
      } else {
        await importLibraryTracks(s, batch);
      }
    case BackupPart.playlists:
      await importPlaylists(s, batch);
    case BackupPart.playlistEntries:
      await importPlaylistEntries(s, batch);
      if (s.heldLibrary case final held?) {
        await importLibraryTracks(s, held);
      }
    case BackupPart.savedItems:
      await importSavedItems(s, batch);
    case BackupPart.savedItemTracks:
      await importSavedItemTracks(s, batch);
    // Not imported.
    default:
      break;
  }
}
