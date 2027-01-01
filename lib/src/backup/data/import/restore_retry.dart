import 'package:hilody/src/foundation/undo_break.dart';
import 'package:clock/clock.dart';
import 'package:drift/drift.dart' show TableUpdate;

import '../../../database/database.dart';
import '../../../library/data/scan/album_resolve_pass.dart';
import '../../../library/domain/scan/album_grouping.dart';
import '../../../library/domain/scan/read_rules.dart';
import '../../../platform/domain/settings_store.dart';
import '../../domain/backup_format.dart';
import 'import_apply.dart';
import 'import_edits.dart';
import 'import_matching.dart';
import 'import_pending.dart';
import 'import_plays.dart';
import 'import_session.dart';
import 'import_songs.dart';
import 'import_tables.dart';
import 'import_tag_edits.dart';

/// Writes the waiting lines that can be written now, with the writers of an
/// import, and forgets them. What the user removed since stays removed.
///
/// Nothing is written while no song is found or can be created and no saved
/// item got its source. Must not run while an import does.
Future<void> retryPending(
  AppDatabase db, {
  required SettingsStore settings,
  required LibraryReadRules readRules,
  required AlbumGrouping grouping,
  required bool androidStorage,
  required Future<void> Function(Set<String> titles) regroup,
  BackupLimits limits = const BackupLimits(),
}) async {
  if (!await hasPending(db)) return;
  final session = ImportSession(
    db,
    settings: settings,
    readRules: readRules,
    grouping: grouping,
    androidStorage: androidStorage,
    regroup: regroup,
    revive: false,
    now: clock.now().millisecondsSinceEpoch,
  );
  try {
    final wrote = await db.transaction(() async {
      await createImportTables(session);
      await prunePending(db);
      // Only a song of a music folder is matched against those of this device.
      await loadDeviceSongs(session, songs: await _waitsForFolder(session));
      await _each(db, BackupPart.sources, limits, (batch, ids) async {
        await applyBatch(session, BackupPart.sources, batch, ids);
      });
      if (!await _anythingToDo(session, limits)) return false;
      for (final part in [
        // Adding a folder shows its hidden songs again: before the exclusions.
        if (undoBreak != 7 && undoBreak != 48) BackupPart.cloudFolders,
        // Before the songs: one in an excluded folder is created hidden.
        BackupPart.excludedFolders,
        if (undoBreak == 48) BackupPart.cloudFolders,
        BackupPart.tracks,
        BackupPart.libraryTracks,
        BackupPart.playlistEntries,
        BackupPart.savedItems,
        BackupPart.savedItemTracks,
        BackupPart.trackUser,
        BackupPart.trackEdits,
        BackupPart.songSpeeds,
        BackupPart.trackLyricsChoices,
        BackupPart.lyricsPins,
        BackupPart.lyricsRejects,
        BackupPart.trackReadingPrefs,
        BackupPart.trackTranslationPrefs,
      ]) {
        await _each(db, part, limits, (batch, ids) async {
          await _recall(session, part, batch);
          await applyBatch(session, part, batch, ids);
        });
      }
      await albumResolvePass(
        db,
        grouping: grouping,
        baseTitleKeys: session.albumTitles,
      );
      db.notifyUpdates({
        for (final table in importedTables) TableUpdate(table),
      });
      return true;
    });
    if (!wrote) return;
    await regroupEdited(session);
    try {
      await loadDuePlays(session);
      // One transaction per batch, its lines read, written and removed
      // together.
      var after = 0;
      var more = true;
      while (more) {
        await runPlayStatsBulk(db, () async {
          final batch = await pendingBatch(
            db,
            BackupPart.plays,
            after,
            limits,
            due: true,
          );
          if (batch == null) {
            more = false;
            return;
          }
          after = batch.ids.last;
          await _recall(session, BackupPart.plays, batch.json);
          await importPlays(session, batch.json);
          await settle(session, BackupPart.plays, batch.json, batch.ids);
        });
      }
      await prunePending(db);
    } finally {
      // The library part is written even when the history fails.
      db.notifyUpdates({const TableUpdate('restore_pending')});
    }
  } finally {
    await dropImportTables(session);
  }
}

Future<void> _each(
  AppDatabase db,
  BackupPart part,
  BackupLimits limits,
  Future<void> Function(String batch, List<int> ids) body,
) async {
  var after = 0;
  while (true) {
    final batch = await pendingBatch(db, part, after, limits);
    if (batch == null) return;
    after = batch.ids.last;
    await body(batch.json, batch.ids);
  }
}

Future<bool> _waitsForFolder(ImportSession s) async =>
    await s.count(
      'SELECT count(*) AS n FROM restore_pending '
      "WHERE part = '${BackupPart.sources.folder}' "
      "AND json_extract(payload, '\$.kind') = '${SourceKind.local}'",
    ) >
    0;

/// Whether a run would write anything. Reads only.
Future<bool> _anythingToDo(ImportSession s, BackupLimits limits) async {
  var creatable = false;
  await _each(s.db, BackupPart.tracks, limits, (batch, _) async {
    await loadSongLines(s, batch);
    await matchSongs(s);
    // No scan creates the songs of an account that has only now been added.
    creatable = creatable || (await creatableSongs(s)).isNotEmpty;
  });
  await resolveClaims(s);
  if (creatable) return true;
  if (await s.count('SELECT count(*) AS n FROM restore_map') > 0) return true;
  // A saved item or a folder needs only its source, and no scan brings that.
  final folders = folderParts.map((p) => "'${p.folder}'").join(', ');
  return await s.count(
        'SELECT count(*) AS n FROM restore_pending AS p '
        'JOIN restore_source AS o ON o.uid = p.source_ref '
        'AND o.source_id IS NOT NULL '
        "WHERE p.part = '${BackupPart.savedItems.folder}' "
        'OR (p.part IN ($folders) AND o.removed = 0)',
      ) >
      0;
}

/// Fills what the lines of [batch] name by the uid of this device, and what
/// the file part before it would have filled.
Future<void> _recall(ImportSession s, BackupPart part, String batch) async {
  if (part == BackupPart.tracks) return;
  await s.run(
    'INSERT OR IGNORE INTO restore_map (uid, track_id) '
    'SELECT x.track, t.id FROM ${lines(['track'])} AS x '
    'JOIN tracks AS t ON t.uid = x.track',
    [batch],
  );
  if (part == BackupPart.playlistEntries) {
    await s.run(
      'INSERT OR IGNORE INTO restore_lists '
      'SELECT x.playlist FROM ${lines(['playlist'])} AS x '
      'WHERE x.playlist IN '
      '(SELECT uid FROM playlists WHERE deleted_at IS NULL)',
      [batch],
    );
  }
  if (part == BackupPart.savedItemTracks) {
    await s.run(
      'INSERT OR IGNORE INTO restore_items '
      'SELECT x.item, i.id FROM ${lines(['item'])} AS x '
      'JOIN saved_items AS i ON i.uid = x.item AND i.deleted_at IS NULL',
      [batch],
    );
  }
}
