import 'dart:convert';

import 'package:hilody/src/foundation/undo_break.dart';

import 'package:drift/drift.dart' show QueryRow;

import '../../../database/tables/library_source_tables.dart' show SourceKind;
import '../../../database/tables/library_track_tables.dart' show TrackStatus;
import '../../../library/data/edits/track_edits_store.dart';
import '../backup_reader.dart' show originalNames;
import 'import_session.dart';

/// The name of the file of a path, in SQL.
String fileName(String path) =>
    "substr($path, length(rtrim($path, replace($path, '/', ''))) + 1)";

const _unmatched = 'b.uid NOT IN (SELECT uid FROM restore_map)';
const _notLost =
    'NOT EXISTS (SELECT 1 FROM restore_lost AS l '
    'WHERE l.uid = b.uid AND l.track_id = r.id)';

const _ofFolder =
    'JOIN restore_source AS s ON s.uid = b.source_uid '
    "AND s.kind = '${SourceKind.local}'";

/// Reads the songs of the music folders, once, before any song is created, and
/// whether those folders were scanned. [songs] false when no line can match one.
Future<void> loadDeviceSongs(ImportSession s, {bool songs = true}) async {
  if (songs) await _loadSongs(s);
  // None turned on is none scanned: the first one is still to come.
  s.foldersScanned =
      await s.count(
        'SELECT count(*) > 0 AND count(m.last_scan_at) = count(*) AS n '
        'FROM source_mounts AS m '
        'JOIN sources AS c ON c.id = m.source_id '
        "WHERE c.kind = '${SourceKind.local}' AND c.deleted_at IS NULL "
        'AND m.enabled = 1',
      ) ==
      1;
}

Future<void> _loadSongs(ImportSession s) async {
  await s.run(
    'INSERT INTO restore_tracks '
    'SELECT t.id, t.source_id, lower(t.locator), ${fileName('t.rel_path')}, '
    't.rel_path, t.size_bytes, t.title, t.artist, t.album, t.duration_ms, '
    'EXISTS (SELECT 1 FROM track_edits AS e WHERE e.track_uid = t.uid), '
    "t.status IN ('${TrackStatus.missing}', '${TrackStatus.hidden}') "
    'FROM tracks AS t JOIN sources AS c ON c.id = t.source_id '
    "WHERE c.kind = '${SourceKind.local}' AND c.deleted_at IS NULL",
  );
  if (undoBreak != 41) await _loadOriginals(s);
  // What a waiting song lost before: a later run must not give it that song.
  await s.run(
    'INSERT OR IGNORE INTO restore_lost SELECT p.row_key, t.id '
    "FROM restore_pending AS p, json_each(p.payload, '\$.lost') AS j "
    "JOIN tracks AS t ON t.uid = j.value WHERE p.part = 'tracks'",
  );
}

/// A song edited here is known by the names of its file, as a line of a backup
/// is; without them it is not matched by its tags.
Future<void> _loadOriginals(ImportSession s) async {
  final edited = await s.rows(
    'SELECT t.id, t.uid, t.locator FROM restore_tracks AS r '
    'JOIN tracks AS t ON t.id = r.id WHERE r.edited = 1',
  );
  if (undoBreak == 42) {
    await s.run('UPDATE restore_tracks SET edited = 0');
  }
  final edits = await readTrackEditsByUids(s.db, [
    for (final row in edited) row.read<String>('uid'),
  ]);
  final originals = <String, List<String?>>{};
  for (final row in edited) {
    if (edits[row.read<String>('uid')] case UsableTrackEdit(:final source?)) {
      final names = originalNames(source, row.read<String>('locator'));
      originals['${row.read<int>('id')}'] = [
        names.title,
        names.artist,
        names.album,
      ];
    }
  }
  if (originals.isEmpty) return;
  await s.run(
    'UPDATE restore_tracks SET edited = 0, '
    "title = json_extract(j.value, '\$[0]'), "
    "artist = json_extract(j.value, '\$[1]'), "
    "album = json_extract(j.value, '\$[2]') "
    'FROM json_each(?) AS j WHERE restore_tracks.id = CAST(j.key AS INTEGER)',
    [jsonEncode(originals)],
  );
}

/// Puts the song lines of [batch] in `restore_batch`.
Future<void> loadSongLines(ImportSession s, String batch) async {
  await s.run('DELETE FROM restore_batch');
  await s.run(
    'INSERT INTO restore_batch '
    "SELECT key, json_extract(value, '\$.uid'), "
    "json_extract(value, '\$.source'), json_extract(value, '\$.locator'), "
    "json_extract(value, '\$.rel_path'), "
    "json_extract(value, '\$.size_bytes'), "
    "json_extract(value, '\$.duration_ms'), "
    "json_extract(value, '\$.title'), json_extract(value, '\$.artist'), "
    "json_extract(value, '\$.album'), "
    "coalesce(json_extract(value, '\$.edited'), 0), value "
    'FROM json_each(?)',
    [batch],
  );
}

/// The same row: the same uid, or the same path in the same source.
Future<void> matchSameSongs(ImportSession s) async {
  await s.run(
    'INSERT OR IGNORE INTO restore_map (uid, track_id) SELECT b.uid, t.id '
    'FROM restore_batch AS b JOIN tracks AS t ON t.uid = b.uid',
  );
  await s.run(
    'INSERT OR IGNORE INTO restore_map (uid, track_id) SELECT b.uid, t.id '
    'FROM restore_batch AS b '
    'JOIN restore_source AS s ON s.uid = b.source_uid '
    'JOIN tracks AS t ON t.source_id = s.source_id '
    'AND t.locator = b.locator',
  );
}

/// Matches the lines of `restore_batch` to songs of the device, each step only
/// when it names exactly one. A song found by its file or tags is only claimed:
/// [resolveClaims] hands it out once every song line was read.
Future<void> matchSongs(ImportSession s) async {
  await matchSameSongs(s);
  // Android's shared storage does not tell letter case apart.
  if (s.androidStorage) {
    await s.run(
      'INSERT OR IGNORE INTO restore_map (uid, track_id) '
      'SELECT b.uid, min(r.id) '
      'FROM restore_batch AS b $_ofFolder '
      'JOIN restore_tracks AS r ON r.source_id = s.source_id '
      'AND r.lk = lower(b.locator) '
      'WHERE $_unmatched GROUP BY b.n HAVING count(*) = 1',
    );
  }
  if (!s.foldersScanned) return;
  await _claimFiles(s);
  // Without an artist the title is only the file name, as in `Track 01`.
  final tagged = await s.rows(
    // A song lost before still counts, so a tie stays one; it is only not
    // taken.
    'SELECT * FROM ('
    'SELECT b.uid, b.rel_path AS wanted, min(r.id) AS id, r.rel_path '
    'FROM restore_batch AS b $_ofFolder '
    'JOIN restore_tracks AS r ON r.title = b.title AND r.artist = b.artist '
    'AND r.album IS b.album AND abs(r.duration_ms - b.duration_ms) <= 2000 '
    'WHERE $_unmatched '
    'AND b.edited = 0 AND r.edited = 0 AND r.gone = 0 '
    'GROUP BY b.n HAVING count(*) = 1) AS f '
    'WHERE NOT EXISTS (SELECT 1 FROM restore_lost AS l '
    'WHERE l.uid = f.uid AND l.track_id = f.id)',
  );
  await _claim(s, {
    for (final row in tagged)
      row.read<String>('uid'): (id: row.read<int>('id'), score: _score(row)),
  });
}

/// The same file under another folder: name and size, then the most folders
/// in common from the end. A tie names nothing.
Future<void> _claimFiles(ImportSession s) async {
  final candidates = await s.rows(
    'SELECT b.uid, b.rel_path AS wanted, r.id, r.rel_path, $_notLost AS free '
    'FROM restore_batch AS b $_ofFolder '
    'JOIN restore_tracks AS r ON r.name = ${fileName('b.rel_path')} '
    'AND r.size_bytes = b.size_bytes '
    'WHERE $_unmatched AND r.gone = 0',
  );
  final best = <String, ({int score, int? id})>{};
  for (final row in candidates) {
    final uid = row.read<String>('uid');
    final score = _score(row);
    final current = best[uid];
    if (current == null || score > current.score) {
      // The best one, lost before, leaves the song waiting.
      final free = row.read<int>('free') == 1;
      best[uid] = (score: score, id: free ? row.read<int>('id') : null);
    } else if (score == current.score) {
      best[uid] = (score: score, id: null);
    }
  }
  await _claim(s, {
    for (final MapEntry(key: uid, value: (:score, :id)) in best.entries)
      if (id != null) uid: (id: id, score: score),
  });
}

/// One statement: after a move most songs of a batch are matched here.
Future<void> _claim(
  ImportSession s,
  Map<String, ({int id, int score})> claims,
) => s.run(
  'INSERT OR IGNORE INTO restore_claim SELECT key, '
  "json_extract(value, '\$[0]'), json_extract(value, '\$[1]') "
  'FROM json_each(?)',
  [
    jsonEncode({
      for (final MapEntry(key: uid, value: (:id, :score)) in claims.entries)
        uid: [id, score],
    }),
  ],
);

/// A song of this device takes one claim: the path most alike, none on a tie,
/// and none when another line already is that song. The others wait, and their
/// waiting line remembers what they lost.
Future<void> resolveClaims(ImportSession s) async {
  // Called for every batch, and the marking below reads every waiting song.
  if (await s.count('SELECT count(*) AS n FROM restore_claim') == 0) return;
  await s.run(
    'INSERT OR IGNORE INTO restore_map SELECT uid, track_id, 1 FROM '
    '(SELECT uid, track_id, score, '
    'max(score) OVER (PARTITION BY track_id) AS top, '
    'count(*) OVER (PARTITION BY track_id, score) AS equals '
    'FROM restore_claim) '
    'WHERE score = top AND equals = 1 '
    '${undoBreak == 40 ? '' : 'AND track_id NOT IN (SELECT track_id FROM restore_map)'}',
  );
  await s.run(
    'UPDATE restore_pending SET payload = json_insert('
    "json_insert(payload, '\$.lost', json('[]')), '\$.lost[#]', t.uid) "
    'FROM restore_claim AS c JOIN tracks AS t ON t.id = c.track_id '
    "WHERE restore_pending.part = 'tracks' "
    'AND restore_pending.row_key = c.uid '
    'AND c.uid NOT IN (SELECT uid FROM restore_map) '
    'AND NOT EXISTS (SELECT 1 FROM '
    "json_each(restore_pending.payload, '\$.lost') WHERE value = t.uid)",
  );
  await s.run('DELETE FROM restore_claim');
}

/// How many path segments the `wanted` and `rel_path` of [row] share at their
/// end.
int _score(QueryRow row) {
  final left = row.read<String>('wanted').split('/').reversed.iterator;
  final right = row.read<String>('rel_path').split('/').reversed.iterator;
  var shared = 0;
  while (left.moveNext() && right.moveNext() && left.current == right.current) {
    shared++;
  }
  return shared;
}
