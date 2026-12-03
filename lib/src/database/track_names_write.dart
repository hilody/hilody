import 'package:drift/drift.dart';

const _chunk = 500;

/// A child table that lists names of a track in tag order. Identifiers come
/// from here, never from input.
enum TrackNameTable {
  artists('track_artists', 'artist_key', 'artist_name'),
  composers('track_composers', 'composer_key', 'composer_name'),
  genres('track_genres', 'genre_key', 'genre_name');

  const TrackNameTable(this.table, this.keyColumn, this.nameColumn);
  final String table;
  final String keyColumn;
  final String nameColumn;
}

/// One `(key, name)` entry of a name list.
typedef TrackName = ({String key, String name});

/// The name lists of one track, by table. A table without an entry, or with
/// an empty list, ends up with no rows for the track.
class TrackNames {
  const TrackNames(this.lists);

  final Map<TrackNameTable, List<TrackName>> lists;
}

/// Writes the name lists of [trackId], in order. The caller holds the
/// transaction and sends the table notifications once per batch (no inner
/// transaction, no notify here).
///
/// A repeated key in one list keeps its first occurrence; positions are then
/// numbered from 0 without gaps. An empty key throws [ArgumentError] (the
/// database would store a group nobody can open). When [fresh] the track row
/// was created in this batch, so it has no rows yet and the DELETE is
/// skipped; otherwise the old rows of every table are replaced.
Future<void> writeTrackNames(
  DatabaseConnectionUser db,
  int trackId,
  TrackNames names, {
  required bool fresh,
}) async {
  for (final table in TrackNameTable.values) {
    final kept = _dedupe(table, names.lists[table] ?? const []);
    if (!fresh) {
      await db.customUpdate(
        'DELETE FROM ${table.table} WHERE track_id = ?',
        variables: [Variable.withInt(trackId)],
      );
    }
    for (var i = 0; i < kept.length; i += _chunk) {
      final end = i + _chunk > kept.length ? kept.length : i + _chunk;
      await db.customInsert(
        'INSERT INTO ${table.table} '
        '(track_id, ${table.keyColumn}, ${table.nameColumn}, position) '
        'VALUES ${List.filled(end - i, '(?, ?, ?, ?)').join(', ')}',
        variables: [
          for (var j = i; j < end; j++) ...[
            Variable.withInt(trackId),
            Variable.withString(kept[j].key),
            Variable.withString(kept[j].name),
            Variable.withInt(j),
          ],
        ],
      );
    }
  }
}

List<TrackName> _dedupe(TrackNameTable table, List<TrackName> list) {
  final seen = <String>{};
  final kept = <TrackName>[];
  for (final n in list) {
    if (n.key.isEmpty) {
      throw ArgumentError.value(n.name, table.table, 'has an empty key');
    }
    if (seen.add(n.key)) kept.add(n);
  }
  return kept;
}

/// One track of a [writeTrackNamesBatch] call.
typedef TrackNamesEntry = ({int trackId, TrackNames names, bool fresh});

/// [writeTrackNames] for many tracks at once, with the same result as
/// calling it for each entry in order (a track listed twice keeps its last
/// names; it is fresh only when its first entry is).
///
/// For tracks that already exist, the current rows of each table are read
/// with one SELECT per chunk of ids and compared with the new list; only a
/// track whose list differs is deleted and rewritten, so an unchanged
/// library costs reads instead of deletes and inserts. Inserts of all
/// rewritten tracks of a table share multi-row statements.
Future<void> writeTrackNamesBatch(
  DatabaseConnectionUser db,
  List<TrackNamesEntry> entries,
) async {
  if (entries.isEmpty) return;
  final names = <int, TrackNames>{};
  final fresh = <int, bool>{};
  for (final e in entries) {
    names[e.trackId] = e.names;
    fresh.putIfAbsent(e.trackId, () => e.fresh);
  }
  final existing = [
    for (final id in names.keys)
      if (!fresh[id]!) id,
  ];
  for (final table in TrackNameTable.values) {
    final wanted = {
      for (final e in names.entries)
        e.key: _dedupe(table, e.value.lists[table] ?? const []),
    };
    final stored = await _readStored(db, table, existing);
    final rewrite = <int>[];
    final deletes = <int>[];
    for (final e in wanted.entries) {
      if (fresh[e.key]!) {
        rewrite.add(e.key);
        continue;
      }
      final old = stored[e.key] ?? const <TrackName>[];
      if (_sameList(old, e.value)) continue;
      if (old.isNotEmpty) deletes.add(e.key);
      rewrite.add(e.key);
    }
    for (var i = 0; i < deletes.length; i += _chunk) {
      final part = deletes.sublist(
        i,
        i + _chunk > deletes.length ? deletes.length : i + _chunk,
      );
      await db.customUpdate(
        'DELETE FROM ${table.table} '
        'WHERE track_id IN (${List.filled(part.length, '?').join(', ')})',
        variables: [for (final id in part) Variable.withInt(id)],
      );
    }
    final rows = [
      for (final id in rewrite)
        for (var p = 0; p < wanted[id]!.length; p++) (id, p, wanted[id]![p]),
    ];
    for (var i = 0; i < rows.length; i += _chunk) {
      final end = i + _chunk > rows.length ? rows.length : i + _chunk;
      await db.customInsert(
        'INSERT INTO ${table.table} '
        '(track_id, ${table.keyColumn}, ${table.nameColumn}, position) '
        'VALUES ${List.filled(end - i, '(?, ?, ?, ?)').join(', ')}',
        variables: [
          for (var j = i; j < end; j++) ...[
            Variable.withInt(rows[j].$1),
            Variable.withString(rows[j].$3.key),
            Variable.withString(rows[j].$3.name),
            Variable.withInt(rows[j].$2),
          ],
        ],
      );
    }
  }
}

bool _sameList(List<TrackName> a, List<TrackName> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].key != b[i].key || a[i].name != b[i].name) return false;
  }
  return true;
}

Future<Map<int, List<TrackName>>> _readStored(
  DatabaseConnectionUser db,
  TrackNameTable table,
  List<int> ids,
) async {
  final out = <int, List<TrackName>>{};
  for (var i = 0; i < ids.length; i += _chunk) {
    final part = ids.sublist(
      i,
      i + _chunk > ids.length ? ids.length : i + _chunk,
    );
    final rows = await db
        .customSelect(
          'SELECT track_id, ${table.keyColumn} AS k, ${table.nameColumn} AS n '
          'FROM ${table.table} '
          'WHERE track_id IN (${List.filled(part.length, '?').join(', ')}) '
          'ORDER BY track_id, position',
          variables: [for (final id in part) Variable.withInt(id)],
        )
        .get();
    for (final r in rows) {
      (out[r.read<int>('track_id')] ??= []).add((
        key: r.read<String>('k'),
        name: r.read<String>('n'),
      ));
    }
  }
  return out;
}
