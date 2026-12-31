import 'dart:convert';

import 'package:drift/drift.dart' show Variable;

import '../../database/app_database.dart';
import '../../foundation/path/posix_path.dart';
import '../../library/data/edits/track_edits_store.dart';
import '../../library/domain/tags/extra_tags.dart' show extraTagsVersion;
import '../domain/backup_columns.dart';
import '../domain/backup_format.dart';

typedef BackupLine = Map<String, Object?>;

/// Ids one `IN (...)` statement takes.
const _idChunk = 500;

/// The base table of each written part and the rows it takes. The columns come
/// from [backupTables].
const _queries = <BackupPart, ({String table, String? where})>{
  BackupPart.playlists: (
    table: 'playlists',
    where: "t.deleted_at IS NULL AND t.kind IS NOT 'queue'",
  ),
  BackupPart.playlistEntries: (
    table: 'playlist_entries',
    where: 't.deleted_at IS NULL',
  ),
  BackupPart.libraryTracks: (
    table: 'tracks',
    where: "t.status = 'remote' AND t.in_library = 1",
  ),
  BackupPart.savedItems: (table: 'saved_items', where: 't.deleted_at IS NULL'),
  BackupPart.savedItemTracks: (table: 'saved_item_tracks', where: null),
  BackupPart.plays: (table: 'play_log', where: 't.deleted_at IS NULL'),
  BackupPart.tracks: (table: 'tracks', where: null),
  BackupPart.sources: (table: 'sources', where: null),
};

/// Tables read along with a base table, by the column that joins them to it.
const _sideTables = <String, ({String base, String key})>{
  'source_mounts': (base: 'sources', key: 'source_id'),
  'track_details': (base: 'tracks', key: 'track_id'),
};

/// Children whose parent may not be in the file (deleted, a saved queue, or
/// made while the export ran).
const _parents = <BackupPart, ({String column, BackupPart part})>{
  BackupPart.playlistEntries: (
    column: 'playlist_id',
    part: BackupPart.playlists,
  ),
  BackupPart.savedItemTracks: (
    column: 'saved_item_id',
    part: BackupPart.savedItems,
  ),
};

/// Reads the lines of one export, batch by batch and one statement at a time:
/// the app has a single connection, so no transaction is held across batches.
/// Parts must be read in [BackupPart] order: `tracks` and `sources` take what
/// the earlier parts named.
class BackupReader {
  BackupReader(this._db, {required this.batchRows});

  final AppDatabase _db;
  final int batchRows;

  /// Referenced table to the ids named so far.
  final _named = <String, Set<int>>{};

  /// Row ids written per parent part.
  final _written = <BackupPart, Set<int>>{};

  Stream<List<BackupLine>> read(BackupPart part) async* {
    final query = _queries[part]!;
    final select = _select(part, query.table);
    if (part == BackupPart.tracks || part == BackupPart.sources) {
      final ids = [...?_named[query.table]]..sort();
      final size = batchRows < _idChunk ? batchRows : _idChunk;
      for (var from = 0; from < ids.length; from += size) {
        final chunk = ids.skip(from).take(size).toList();
        final marks = List.filled(chunk.length, '?').join(', ');
        final rows = await _query(
          '$select WHERE t.rowid IN ($marks) ORDER BY t.rowid',
          chunk,
        );
        yield await _lines(part, rows);
      }
      return;
    }
    final where = query.where == null ? '' : ' AND ${query.where}';
    var after = 0;
    while (true) {
      final rows = await _query(
        '$select WHERE t.rowid > ?$where ORDER BY t.rowid LIMIT ?',
        [after, batchRows],
      );
      if (rows.isEmpty) return;
      after = rows.last['_at']! as int;
      yield await _lines(part, rows);
      if (rows.length < batchRows) return;
    }
  }

  Future<List<BackupLine>> _query(String sql, List<int> arguments) async {
    final rows = await _db
        .customSelect(sql, variables: [for (final a in arguments) Variable(a)])
        .get();
    return [for (final row in rows) row.data];
  }

  /// `SELECT … FROM` of a part. Keys starting with `_` are for this class and
  /// never reach the file.
  String _select(BackupPart part, String base) {
    final fields = <String>['t.rowid AS "_at"'];
    final joins = StringBuffer();
    var n = 0;
    for (final MapEntry(key: table, value: declared) in backupTables.entries) {
      final columns = declared.columns[part];
      // A list has many rows per song: read apart, by [_nameLists].
      if (columns == null || backupListTables.contains(table)) continue;
      var alias = 't';
      if (table != base) {
        final side = _sideTables[table]!;
        assert(side.base == base);
        alias = 'j${n++}';
        joins.write(
          ' LEFT JOIN "$table" AS $alias ON $alias."${side.key}" = t.id',
        );
      }
      for (final column in columns) {
        final field = backupFieldName(table, column);
        final reference = backupReferences[column];
        if (reference == null) {
          fields.add('$alias."$column" AS "$field"');
          continue;
        }
        // CROSS JOIN keeps `t` the outer loop, so paging stays a range scan.
        final join = column == 'origin_source_id' ? 'LEFT' : 'CROSS';
        final target = 'j${n++}';
        joins.write(
          ' $join JOIN "${reference.table}" AS $target '
          'ON $target.id = $alias."$column"',
        );
        fields
          ..add('$target.uid AS "$field"')
          ..add('$alias."$column" AS "_$column"');
      }
    }
    if (part == BackupPart.libraryTracks) {
      // The part is a list of songs: each row names itself.
      fields
        ..add('t.uid AS "track"')
        ..add('t.id AS "_track_id"');
    }
    return 'SELECT ${fields.join(', ')} FROM "$base" AS t$joins';
  }

  Future<List<BackupLine>> _lines(
    BackupPart part,
    List<BackupLine> rows,
  ) async {
    final parent = _parents[part];
    final edits = part == BackupPart.tracks
        ? await readTrackEditsByUids(_db, [
            for (final row in rows) row['uid']! as String,
          ])
        : const <String, StoredTrackEdit>{};
    final names = part == BackupPart.tracks
        ? await _nameLists([for (final row in rows) row['_at']! as int])
        : const <int, Map<String, List<String>>>{};
    final lines = <BackupLine>[];
    for (final row in rows) {
      if (parent != null &&
          !(_written[parent.part]?.contains(row['_${parent.column}']) ??
              false)) {
        continue;
      }
      if (part == BackupPart.playlists || part == BackupPart.savedItems) {
        (_written[part] ??= {}).add(row['_at']! as int);
      }
      for (final MapEntry(:key, value: reference) in backupReferences.entries) {
        if (row['_$key'] case final int id) {
          (_named[reference.table] ??= {}).add(id);
        }
      }
      final line = <String, Object?>{
        for (final MapEntry(:key, :value) in row.entries)
          if (!key.startsWith('_') && value != null) key: value,
        ...?names[row['_at']],
      };
      if (part == BackupPart.savedItems) {
        line['snapshot_json'] = _snapshot(line['snapshot_json']! as String);
      }
      if (part == BackupPart.tracks) {
        _extraTags(line);
        final edit = edits[line['uid']];
        if (edit != null) _originalNames(line, edit);
      }
      lines.add(line);
    }
    return lines;
  }

  /// Track id to field to the names of that list. [ids] are one chunk.
  Future<Map<int, Map<String, List<String>>>> _nameLists(List<int> ids) async {
    final out = <int, Map<String, List<String>>>{};
    final marks = List.filled(ids.length, '?').join(', ');
    for (final table in backupListTables) {
      final column = backupTables[table]?.columns[BackupPart.tracks]?.single;
      if (column == null) continue;
      final field = backupFieldName(table, column);
      final rows = await _query(
        'SELECT track_id, "$column" AS name FROM "$table" '
        'WHERE track_id IN ($marks) ORDER BY track_id, position',
        ids,
      );
      for (final row in rows) {
        ((out[row['track_id']! as int] ??= {})[field] ??= []).add(
          row['name']! as String,
        );
      }
    }
    return out;
  }
}

Map<String, Object?>? _object(String raw) {
  try {
    final decoded = jsonDecode(raw);
    return decoded is Map<String, Object?> ? decoded : null;
  } on FormatException {
    return null;
  }
}

/// The snapshot without the id of a pending "remove" action of this session.
String _snapshot(String raw) {
  final object = _object(raw);
  if (object == null) return '{}';
  return jsonEncode(object..remove('_unsave'));
}

/// Turns the `extra_tags` blob into the `online` and `extra_tags` fields,
/// with the declared keys only.
void _extraTags(BackupLine line) {
  final raw = line.remove('extra_tags');
  if (raw is! String) return;
  final blob = _object(raw);
  if (blob == null) return;
  final kept = {
    for (final key in backupExtraTagKeys)
      if (key != 'online' && blob[key] != null) key: blob[key],
  };
  if (kept.isNotEmpty) line['extra_tags'] = kept;
  // As the app reads them: ids of another blob version mean something else.
  if (blob['v'] == extraTagsVersion && blob['online'] != null) {
    line['online'] = blob['online'];
  }
}

/// An edited song's row holds the edited names; matching on another device
/// needs the names of the file or source. Without them the line says
/// `edited: true`.
void _originalNames(BackupLine line, StoredTrackEdit edit) {
  final source = edit is UsableTrackEdit ? edit.source : null;
  if (source == null) {
    line['edited'] = true;
    return;
  }
  String? joined(List<String> names) => names.isEmpty ? null : names.join('; ');
  final title = source.titleFromFilename ? null : source.title;
  final names = {
    // As the row builder falls back for a file without a title tag.
    'title': title ?? fileStemOf(line['locator']! as String),
    'artist': source.artistText ?? joined(source.artists),
    'album': source.album,
    'album_artist': joined(source.albumArtists),
  };
  for (final MapEntry(:key, :value) in names.entries) {
    if (value == null) {
      line.remove(key);
    } else {
      line[key] = value;
    }
  }
}
