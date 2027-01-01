/// The waiting lines of `restore_pending`: a line whose song or source is not
/// here is kept as it was read, and written by a later run.
library;

import 'package:hilody/src/foundation/undo_break.dart';
import 'package:drift/drift.dart';

import '../../../database/database.dart';
import '../../../database/playlist_entry_sql.dart' show jsonList;
import '../../domain/backup_format.dart';
import 'import_edits.dart' show notAiReading;
import 'import_matching.dart' show fileName;
import 'import_plays.dart';
import 'import_session.dart';

/// Song lines of music folders stay even when matched: [prunePending] keeps
/// those that may claim the same file as a waiting one.
const _localSources =
    "SELECT uid FROM restore_source WHERE kind = '${SourceKind.local}'";

/// Parts that are not the user's own: they only serve the lines naming them.
const _serving = ['tracks', 'sources', 'excluded_folders', 'cloud_folders'];

String get _userRows =>
    'part NOT IN '
    '(${[..._serving, unexcludedPart].map((p) => "'$p'").join(', ')})';

Selectable<int> pendingCount(AppDatabase db) => db
    .customSelect(
      'SELECT count(*) AS n FROM restore_pending WHERE $_userRows',
      readsFrom: {db.restorePending},
    )
    .map((row) => row.read<int>('n'));

Future<void> dropPending(AppDatabase db) => db.customUpdate(
  undoBreak == 24
      ? 'DELETE FROM restore_pending'
      : "DELETE FROM restore_pending WHERE part <> '$unexcludedPart'",
  updates: {db.restorePending},
  updateKind: UpdateKind.delete,
);

Future<bool> hasPending(AppDatabase db) async =>
    (await db
            .customSelect(
              'SELECT 1 FROM restore_pending '
              "WHERE part <> '$unexcludedPart' LIMIT 1",
            )
            .get())
        .isNotEmpty;

String _field(String name) => "json_extract(x.value, '\$.$name')";

/// The uid this device has for the song of a line, when it is here.
final _deviceTrack =
    'coalesce((SELECT t.uid FROM restore_map AS m '
    'JOIN tracks AS t ON t.id = m.track_id WHERE m.uid = ${_field('track')}), '
    '${_field('track')})';

/// The uid this device has for the saved item of a line, when it is here.
final _deviceItem =
    'coalesce((SELECT i.uid FROM restore_items AS r '
    'JOIN saved_items AS i ON i.id = r.id WHERE r.uid = ${_field('item')}), '
    '${_field('item')})';

final _unmapped = '${_field('track')} NOT IN (SELECT uid FROM restore_map)';

/// How the lines of one part wait: which of them, under which key, and what of
/// them is rewritten so a later run reads it without the other lines.
({String key, String? track, String? source, String payload, String where})?
_waiting(BackupPart part, {required bool retry}) {
  final uid = _field('uid');
  final track = _deviceTrack;
  final withTrack = "json_set(x.value, '\$.track', $track)";
  return switch (part) {
    BackupPart.sources => (
      key: uid,
      track: null,
      source: uid,
      payload: 'x.value',
      where: 'true',
    ),
    BackupPart.tracks => (
      key: uid,
      track: uid,
      source: _field('source'),
      payload: 'x.value',
      where:
          '$uid NOT IN (SELECT uid FROM restore_map) '
          'OR ${_field('source')} IN ($_localSources)',
    ),
    BackupPart.libraryTracks => (
      key: _field('track'),
      track: track,
      source: null,
      payload: withTrack,
      where: _unmapped,
    ),
    // An entry of a list that is gone waits for nothing.
    BackupPart.playlistEntries => (
      key: uid,
      track: track,
      source: null,
      payload: withTrack,
      where:
          '$_unmapped AND ${_field('playlist')} IN '
          '(SELECT uid FROM restore_lists) AND ${_field('playlist')} IN '
          '(SELECT uid FROM playlists WHERE deleted_at IS NULL)',
    ),
    BackupPart.savedItems => (
      key: uid,
      track: null,
      source: _field('source'),
      payload: 'x.value',
      where:
          '${_field('kind')} IN '
          '(${SavedItemKind.values.map((k) => "'$k'").join(', ')}) '
          'AND ${_field('source')} NOT IN '
          '(SELECT uid FROM restore_source WHERE source_id IS NOT NULL)',
    ),
    BackupPart.savedItemTracks => (
      key: 'json_array(${_field('item')}, ${_field('track')})',
      track: track,
      source: null,
      payload: "json_set(x.value, '\$.item', $_deviceItem, '\$.track', $track)",
      where:
          '(${_field('item')} IN (SELECT uid FROM restore_items) '
          'AND $_unmapped) OR ${_field('item')} IN '
          '(SELECT row_key FROM restore_pending '
          "WHERE part = '${BackupPart.savedItems.folder}')",
    ),
    // A retry also keeps the play of a song cleaned up since it was matched:
    // its song line is still here to create it again.
    BackupPart.plays => (
      key: uid,
      track: track,
      source: null,
      payload:
          "json_set($withTrack, '\$.context_ref', CASE WHEN "
          '${_field('context_ref')} IN (SELECT value FROM json_each(?2)) '
          'THEN NULL ELSE ${_field('context_ref')} END)',
      where: retry
          ? 'NOT EXISTS (SELECT 1 FROM restore_map AS m '
                'JOIN tracks AS t ON t.id = m.track_id '
                'WHERE m.uid = ${_field('track')})'
          : _unmapped,
    ),
    // One line per song; a reject is one per refused result.
    BackupPart.trackUser ||
    BackupPart.trackEdits ||
    BackupPart.songSpeeds ||
    BackupPart.trackLyricsChoices ||
    BackupPart.lyricsPins ||
    BackupPart.trackTranslationPrefs => (
      key: _field('track'),
      track: track,
      source: null,
      payload: withTrack,
      where: _unmapped,
    ),
    BackupPart.trackReadingPrefs => (
      key: _field('track'),
      track: track,
      source: null,
      payload: withTrack,
      where: undoBreak == 51 ? _unmapped : '$_unmapped AND $notAiReading',
    ),
    BackupPart.lyricsRejects => (
      key:
          'json_array(${_field('track')}, ${_field('provider_id')}, '
          '${_field('remote_id')})',
      track: track,
      source: null,
      payload: withTrack,
      where: _unmapped,
    ),
    // Waits while its source is not here, or is removed.
    BackupPart.excludedFolders || BackupPart.cloudFolders => (
      key: uid,
      track: null,
      source: _field('source'),
      payload: 'x.value',
      where:
          '${_field('source')} NOT IN (SELECT uid FROM restore_source '
          'WHERE source_id IS NOT NULL AND removed = 0)',
    ),
    _ => null,
  };
}

/// After the lines of [batch] were written: keeps those that still wait and
/// forgets the others. Runs in the transaction of the write.
///
/// [ids] are the rows the batch was read from, in its order; null for a batch
/// of a file, whose waiting lines replace the ones of an earlier file.
Future<void> settle(
  ImportSession s,
  BackupPart part,
  String batch, [
  List<int>? ids,
]) async {
  final retry = ids != null;
  // Song and source lines stay until nothing names them.
  if (retry && (part == BackupPart.tracks || part == BackupPart.sources)) {
    return;
  }
  final waiting = _waiting(part, retry: retry);
  if (waiting == null) return;
  await s.run('DELETE FROM restore_wait');
  await s.run(
    'INSERT INTO restore_wait SELECT x.key, ${waiting.key}, '
    '${waiting.track ?? 'NULL'}, ${waiting.source ?? 'NULL'}, '
    '${waiting.payload} FROM json_each(?1) AS x WHERE ${waiting.where}',
    [
      batch,
      if (part == BackupPart.plays)
        jsonList(await foreignContexts(s, batch)).value,
    ],
  );
  if (!_serving.contains(part.folder)) {
    s.waiting += await s.count('SELECT count(*) AS n FROM restore_wait');
  }
  if (ids != null) {
    final rows = jsonList(ids.map((id) => '$id')).value;
    await s.run(
      'DELETE FROM restore_pending WHERE id IN '
      '(SELECT CAST(value AS INTEGER) FROM json_each(?) '
      'WHERE key NOT IN (SELECT n FROM restore_wait))',
      [rows],
    );
    await s.run(
      'UPDATE restore_pending SET track_ref = w.track, payload = w.payload '
      'FROM restore_wait AS w, json_each(?) AS j '
      'WHERE j.key = w.n AND restore_pending.id = CAST(j.value AS INTEGER) '
      // A line that says the same is not written: it may hold long lyrics.
      'AND (${undoBreak == 47 ? '1 OR ' : ''}'
      'restore_pending.payload IS NOT w.payload '
      'OR restore_pending.track_ref IS NOT w.track)',
      [rows],
    );
    return;
  }
  await s.run(
    'INSERT INTO restore_pending '
    '(part, row_key, track_ref, source_ref, payload) '
    'SELECT ?, k, track, source, payload FROM restore_wait WHERE true '
    'ON CONFLICT (part, row_key) DO UPDATE SET '
    'track_ref = excluded.track_ref, source_ref = excluded.source_ref, '
    // A file does not know what its song lost on this device.
    "payload = CASE WHEN json_type(restore_pending.payload, '\$.lost') "
    "IS NULL THEN excluded.payload ELSE json_set(excluded.payload, '\$.lost', "
    "json_extract(restore_pending.payload, '\$.lost')) END",
    [part.folder],
  );
  if (part == BackupPart.tracks || part == BackupPart.sources) return;
  // A line written now no longer waits from an earlier file.
  await s.run(
    'DELETE FROM restore_pending WHERE part = ? AND row_key IN '
    '(SELECT ${waiting.key} FROM json_each(?) AS x '
    'WHERE x.key NOT IN (SELECT n FROM restore_wait))',
    [part.folder, batch],
  );
}

const _named =
    'SELECT track_ref FROM restore_pending '
    "WHERE part NOT IN ('tracks', 'sources') AND track_ref IS NOT NULL";

/// What two song lines share when they may claim the same file: name and size,
/// or the tags. NULL without an artist, which matches nothing by tags. Read from
/// a `payload` column; the export picks the copies of a song by them too.
final songFileKey =
    'json_array(${fileName("json_extract(payload, '\$.rel_path')")}, '
    "json_extract(payload, '\$.size_bytes'))";
const songTagKey =
    "CASE WHEN json_extract(payload, '\$.artist') IS NOT NULL THEN "
    "json_array(json_extract(payload, '\$.title'), "
    "json_extract(payload, '\$.artist'), "
    "json_extract(payload, '\$.album')) END";

/// The [key] of every song line of a music folder that another line names.
String _namedKeys(String key) =>
    'SELECT $key AS k FROM restore_pending '
    "WHERE part = 'tracks' AND track_ref IN ($_named) AND source_ref IN "
    "(SELECT row_key FROM restore_pending WHERE part = 'sources' "
    "AND json_extract(payload, '\$.kind') = '${SourceKind.local}') "
    'AND k IS NOT NULL';

/// Removes the song and source lines no other line names, but for the song
/// lines that may claim the file of a named one: without them it would look
/// like the only song for that file.
Future<void> prunePending(AppDatabase db) async {
  await db.customUpdate(
    "DELETE FROM restore_pending WHERE part = 'tracks' "
    'AND track_ref NOT IN ($_named) '
    'AND $songFileKey NOT IN (${_namedKeys(songFileKey)}) '
    'AND coalesce($songTagKey NOT IN (${_namedKeys(songTagKey)}), 1)',
    updates: {db.restorePending},
    updateKind: UpdateKind.delete,
  );
  await db.customUpdate(
    "DELETE FROM restore_pending WHERE part = 'sources' AND source_ref "
    'NOT IN (SELECT source_ref FROM restore_pending '
    "WHERE part <> 'sources' AND source_ref IS NOT NULL)",
    updates: {db.restorePending},
    updateKind: UpdateKind.delete,
  );
}

/// Puts in `restore_due` the waiting plays whose song is found now, by the
/// index on the song: the others are neither read nor rewritten.
Future<void> loadDuePlays(ImportSession s) => s.run(
  'INSERT INTO restore_due SELECT id FROM restore_pending '
  'WHERE track_ref IN (SELECT uid FROM restore_map) '
  "AND +part = '${BackupPart.plays.folder}'",
);

/// The next waiting lines of [part] after the row [after], as the batch of a
/// file: at most as many rows and bytes, or one longer line. Null when none.
/// With [due], only the rows of `restore_due`.
Future<({String json, List<int> ids})?> pendingBatch(
  AppDatabase db,
  BackupPart part,
  int after,
  BackupLimits limits, {
  bool due = false,
}) async {
  final ids = <int>[];
  var bytes = 1;
  for (final row
      in await db
          .customSelect(
            // The `+` walks the ids once instead of sorting the part for
            // every batch.
            due
                ? 'SELECT p.id, length(CAST(p.payload AS BLOB)) AS size '
                      'FROM restore_due AS d '
                      'CROSS JOIN restore_pending AS p ON p.id = d.id '
                      'WHERE d.id > ? AND p.part = ? ORDER BY d.id LIMIT ?'
                : 'SELECT id, length(CAST(payload AS BLOB)) AS size '
                      'FROM restore_pending WHERE id > ? AND +part = ? '
                      'ORDER BY id LIMIT ?',
            variables: [
              Variable(after),
              Variable(part.folder),
              Variable(limits.batchRows),
            ],
          )
          .get()) {
    final size = row.read<int>('size') + 1;
    if (ids.isNotEmpty && bytes + size > limits.batchBytes) break;
    bytes += size;
    ids.add(row.read<int>('id'));
  }
  if (ids.isEmpty) return null;
  final lines = await db
      .customSelect(
        'SELECT payload FROM restore_pending WHERE id IN '
        '(SELECT CAST(value AS INTEGER) FROM json_each(?)) ORDER BY id',
        variables: [jsonList(ids.map((id) => '$id'))],
      )
      .get();
  return (
    json: '[${lines.map((row) => row.read<String>('payload')).join(',')}]',
    ids: ids,
  );
}
