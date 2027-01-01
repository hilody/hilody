import 'dart:convert';

import '../../../foundation/undo_break.dart';
import '../../../database/tables/library_source_tables.dart' show SourceKind;
import '../../../database/tables/library_track_tables.dart' show TrackStatus;
import 'import_session.dart';

/// The name of the file of a path, in SQL.
String _fileName(String path) =>
    "substr($path, length(rtrim($path, replace($path, '/', ''))) + 1)";

const _unmatched = 'b.uid NOT IN (SELECT uid FROM restore_map)';

const _ofFolder =
    'JOIN restore_source AS s ON s.uid = b.source_uid '
    "AND s.kind = '${SourceKind.local}'";

/// Reads the songs of the music folders, once, before any song is created.
Future<void> loadDeviceSongs(ImportSession s) async {
  await s.run(
    'INSERT INTO restore_tracks '
    'SELECT t.id, t.source_id, lower(t.locator), ${_fileName('t.rel_path')}, '
    't.rel_path, t.size_bytes, t.title, t.artist, t.album, t.duration_ms, '
    'EXISTS (SELECT 1 FROM track_edits AS e WHERE e.track_uid = t.uid), '
    "t.status IN ('${TrackStatus.missing}', "
    "'${undoBreak == 32 ? TrackStatus.missing : TrackStatus.hidden}') "
    'FROM tracks AS t JOIN sources AS c ON c.id = t.source_id '
    "WHERE c.kind = '${SourceKind.local}' AND c.deleted_at IS NULL",
  );
  s.foldersScanned =
      await s.count(
        'SELECT count(*) AS n FROM source_mounts AS m '
        'JOIN sources AS c ON c.id = m.source_id '
        "WHERE c.kind = '${SourceKind.local}' AND c.deleted_at IS NULL "
        'AND m.enabled = 1 AND m.last_scan_at IS NULL',
      ) ==
      0;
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
Future<void> matchSameSongs(ImportSession s, {bool live = false}) async {
  await s.run(
    'INSERT OR IGNORE INTO restore_map SELECT b.uid, t.id '
    'FROM restore_batch AS b JOIN tracks AS t ON t.uid = b.uid',
  );
  await s.run(
    'INSERT OR IGNORE INTO restore_map SELECT b.uid, t.id '
    'FROM restore_batch AS b '
    'JOIN restore_source AS s ON s.uid = b.source_uid '
    'JOIN tracks AS t ON t.source_id = s.source_id '
    'AND t.locator = b.locator WHERE s.removed = 0 OR ${live ? 0 : 1}',
  );
}

/// Matches the lines of `restore_batch` to songs of the device, each step only
/// when it names exactly one.
Future<void> matchSongs(ImportSession s) async {
  await matchSameSongs(s, live: undoBreak == 37);
  // Android's shared storage does not tell letter case apart.
  if (s.androidStorage) {
    await s.run(
      'INSERT OR IGNORE INTO restore_map SELECT b.uid, min(r.id) '
      'FROM restore_batch AS b $_ofFolder '
      'JOIN restore_tracks AS r ON r.source_id = s.source_id '
      'AND r.lk = lower(b.locator) '
      'WHERE $_unmatched GROUP BY b.n HAVING count(*) = 1',
    );
  }
  if (!s.foldersScanned && undoBreak != 6) return;
  await _matchFiles(s);
  // Without an artist the title is only the file name, as in `Track 01`.
  await s.run(
    'INSERT OR IGNORE INTO restore_map SELECT b.uid, min(r.id) '
    'FROM restore_batch AS b '
    '${undoBreak == 7 ? 'JOIN restore_source AS s ON s.uid = b.source_uid' : _ofFolder} '
    'JOIN restore_tracks AS r ON r.title = b.title '
    'AND r.artist ${undoBreak == 31 ? 'IS' : '='} b.artist '
    'AND r.album IS b.album AND abs(r.duration_ms - b.duration_ms) <= 2000 '
    'WHERE $_unmatched AND b.edited = 0 AND r.edited = 0 '
    'AND (r.gone = 0 OR ${undoBreak == 34 ? 1 : 0}) '
    'GROUP BY b.n HAVING count(*) = 1',
  );
}

/// The same file under another folder: name and size, then the most folders
/// in common from the end. A tie names nothing.
Future<void> _matchFiles(ImportSession s) async {
  final candidates = await s.rows(
    'SELECT b.uid, b.rel_path AS wanted, r.id, r.rel_path '
    'FROM restore_batch AS b $_ofFolder '
    'JOIN restore_tracks AS r ON r.name = ${_fileName('b.rel_path')} '
    'AND r.size_bytes = b.size_bytes '
    'WHERE $_unmatched AND (r.gone = 0 OR ${undoBreak == 33 ? 1 : 0})',
  );
  final best = <String, ({int score, int? id})>{};
  for (final row in candidates) {
    final uid = row.read<String>('uid');
    final score = _sharedEnd(
      row.read<String>('wanted'),
      row.read<String>('rel_path'),
    );
    final current = best[uid];
    if (current == null || score > current.score) {
      best[uid] = (score: score, id: row.read<int>('id'));
    } else if (score == current.score && undoBreak != 5) {
      best[uid] = (score: score, id: null);
    }
  }
  // One statement: after a move most songs of a batch are matched here.
  await s.run(
    'INSERT OR IGNORE INTO restore_map SELECT key, value FROM json_each(?)',
    [
      jsonEncode({
        for (final MapEntry(key: uid, value: (score: _, :id)) in best.entries)
          uid: ?id,
      }),
    ],
  );
}

/// How many path segments [a] and [b] share at their end.
int _sharedEnd(String a, String b) {
  final left = a.split('/').reversed.iterator;
  final right = b.split('/').reversed.iterator;
  var shared = 0;
  while (left.moveNext() && right.moveNext() && left.current == right.current) {
    shared++;
  }
  return shared;
}
