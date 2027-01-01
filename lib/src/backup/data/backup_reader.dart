import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart' show Variable;

import '../../database/app_database.dart';
import '../../database/tables/library_cover_tables.dart' show CustomCoverKinds;
import '../../database/tables/library_source_tables.dart' show SourceKind;
import '../../database/tables/library_track_edits_tables.dart'
    show TrackEditSourceKind;
import '../../database/tables/library_track_tables.dart' show TrackStatus;
import '../../database/tables/plugin_tables.dart' show PluginOriginValues;
import '../../foundation/path/posix_path.dart';
import '../../library/data/edits/track_edits_store.dart';
import '../../library/domain/scan/release_type.dart';
import '../../library/domain/tags/extra_tags.dart' show extraTagsVersion;
import '../../library/domain/tags/track_edits.dart';
import '../../media/domain/library_keys.dart';
import '../../platform/domain/settings_store.dart';
import '../domain/backup_columns.dart';
import '../domain/backup_format.dart';
import '../domain/shareable_link.dart';
import 'import/import_pending.dart' show songFileKey, songTagKey;

typedef BackupLine = Map<String, Object?>;

/// The long texts of the parts whose batch is bounded by size too.
const _longColumns = <BackupPart, List<String>>{
  BackupPart.lyricsPins: [
    'synced_text',
    'plain_text',
    'romanized_text',
    'ruby_json',
  ],
  BackupPart.trackEdits: ['edits', 'source'],
};

/// Rows measured for one such batch.
const _measuredRows = 500;

/// Ids one `IN (...)` statement takes.
const _idChunk = 500;

/// The tables of the installed lists: the `type` of their lines and the rows
/// they take. `manifest` is read for the name of a skin and nothing else.
const _installedLists = <String, ({String type, String? where, bool manifest})>{
  'plugins': (type: 'plugin', where: 't.removed_at IS NULL', manifest: false),
  'skins': (type: 'skin', where: 't.removed_at IS NULL', manifest: true),
  'ai_store_skills': (type: 'skill', where: null, manifest: false),
  'plugin_repos': (type: 'repo', where: null, manifest: false),
};

/// The `settings` and `ai_guides` lines: one per stored key of [keys]. A key
/// never written has no line, and no key outside [keys] is ever read.
List<BackupLine> settingLines(SettingsStore store, Iterable<String> keys) => [
  for (final key in keys)
    if (_settingValue(key, store.read(key)) case final Object value)
      {'key': key, 'value': value},
];

Object? _settingValue(String key, Object? value) => switch (key) {
  // `used` says when this device used each source: only the pins go.
  'online.sources' => switch (value) {
    {'pins': final List<Object?> pins} => {
      'pins': [...pins.whereType<String>()],
    },
    _ => null,
  },
  // `installedAt` belongs to the install on this device.
  'lyrics.reading.ai_plugin' => switch (value) {
    {'id': final String id} => {'id': id},
    _ => null,
  },
  _ => value,
};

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
  BackupPart.trackUser: (
    table: 'tracks',
    // A cleared rating or offset keeps its time: the later change wins.
    where:
        '(t.rating IS NOT NULL OR t.rating_updated_at IS NOT NULL '
        'OR t.lyrics_offset_ms <> 0 OR t.lyrics_offset_updated_at IS NOT NULL '
        'OR t.excluded_at IS NOT NULL)',
  ),
  // Its rows of songs no longer in the table are left out by the join on the
  // song: the user cannot see those songs.
  BackupPart.trackEdits: (table: 'track_edits', where: null),
  BackupPart.songSpeeds: (table: 'song_speeds', where: null),
  BackupPart.trackLyricsChoices: (table: 'track_lyrics_choices', where: null),
  BackupPart.lyricsPins: (table: 'lyrics_pins', where: null),
  BackupPart.lyricsRejects: (table: 'lyrics_rejects', where: null),
  BackupPart.trackReadingPrefs: (table: 'track_reading_prefs', where: null),
  BackupPart.trackTranslationPrefs: (
    table: 'track_translation_prefs',
    where: null,
  ),
  BackupPart.excludedFolders: (
    table: 'excluded_folders',
    where: 't.deleted_at IS NULL',
  ),
  // Removing an account leaves its folders live.
  BackupPart.cloudFolders: (
    table: 'remote_library_folders',
    where:
        't.deleted_at IS NULL AND EXISTS (SELECT 1 FROM sources AS s '
        'WHERE s.id = t.source_id AND s.deleted_at IS NULL)',
  ),
  // Its two settings are lines of their own, from [settingLines].
  BackupPart.aiGuides: (table: 'ai_skills', where: null),
  // A saved queue is not exported, so neither is its cover.
  BackupPart.customCovers: (
    table: 'custom_covers',
    where:
        "(t.kind <> 'playlist' OR EXISTS (SELECT 1 FROM playlists AS p "
        'WHERE p.uid = t.item_key AND p.deleted_at IS NULL '
        "AND p.kind IS NOT 'queue'))",
  ),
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
/// the earlier parts named, `tracks` with the copies of those songs. [BackupPart.settings] is not in the database.
class BackupReader {
  BackupReader(this._db, {required this.batchRows, this.batchBytes = 4 << 20});

  final AppDatabase _db;
  final int batchRows;

  /// The long text one batch may hold; a single row may be longer.
  final int batchBytes;

  /// Referenced table to the ids named so far.
  final _named = <String, Set<int>>{};

  /// Source number to its uid, null when there is no such source.
  final _sourceUids = <int, Object?>{};

  /// Row ids written per parent part.
  final _written = <BackupPart, Set<int>>{};

  /// Lines left out here, for the count of the manifest.
  int dropped = 0;

  Stream<List<BackupLine>> read(BackupPart part) async* {
    if (part == BackupPart.installed) {
      for (final MapEntry(key: table, value: list) in _installedLists.entries) {
        yield* _pages(
          part,
          _select(part, table, [
            "'${list.type}' AS \"type\"",
            if (list.manifest) 't.manifest_json AS "_manifest"',
          ]),
          list.where,
        );
      }
      return;
    }
    // Every account is listed, also one that no song and no folder names.
    if (part == BackupPart.cloudFolders) {
      final accounts = await _query(
        'SELECT id FROM sources WHERE deleted_at IS NULL AND kind NOT IN '
        "('${SourceKind.local}', '${SourceKind.plugin}')",
        const [],
      );
      (_named['sources'] ??= {}).addAll([
        for (final row in accounts) row['id']! as int,
      ]);
    }
    if (part == BackupPart.tracks) await _nameCopies();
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
    // Rated songs: few match and no index finds them, so a LIMIT on the matches
    // would walk the whole table in one statement. Long texts: the end of a
    // batch is measured first.
    if (part == BackupPart.trackUser || _longColumns.containsKey(part)) {
      final where = query.where == null ? '' : ' AND ${query.where}';
      var after = 0;
      while (true) {
        final end = await _rangeEnd(part, query.table, after);
        if (end == null) return;
        final rows = await _query(
          '$select WHERE t.rowid > ? AND t.rowid <= ?$where ORDER BY t.rowid',
          [after, end],
        );
        after = end;
        yield await _lines(part, rows);
      }
    }
    yield* _pages(part, select, query.where);
  }

  /// Names the songs of the music folders that may claim the same file as a
  /// named one: without them another device would take the named one for the
  /// only song of that file.
  Future<void> _nameCopies() async {
    final named = _named['tracks'];
    if (named == null) return;
    await _db.customStatement('DROP TABLE IF EXISTS temp.backup_song_keys');
    await _db.customStatement(
      'CREATE TEMP TABLE backup_song_keys (k TEXT PRIMARY KEY)',
    );
    try {
      final ids = named.toList();
      for (var from = 0; from < ids.length; from += _idChunk) {
        final chunk = ids.skip(from).take(_idChunk).toList();
        final marks = List.filled(chunk.length, '?').join(', ');
        final songs = await _songsByFileAndTags('t.id IN ($marks)', chunk);
        await _db.customStatement(
          'INSERT OR IGNORE INTO backup_song_keys SELECT k FROM '
          '(SELECT $songFileKey AS k FROM '
          '(SELECT value AS payload FROM json_each(?1)) UNION ALL '
          'SELECT $songTagKey FROM '
          '(SELECT value AS payload FROM json_each(?1))) WHERE k IS NOT NULL',
          [jsonEncode(songs)],
        );
      }
      var after = 0;
      while (true) {
        final songs = await _songsByFileAndTags(
          // A lost or hidden copy has no file to claim on another device.
          "c.deleted_at IS NULL AND t.status = '${TrackStatus.present}' "
          'AND t.id > ? ORDER BY t.id LIMIT ?',
          [after, batchRows],
        );
        if (songs.isEmpty) break;
        after = songs.last['id']! as int;
        final copies = await _db
            .customSelect(
              "SELECT json_extract(payload, '\$.id') AS id FROM "
              '(SELECT value AS payload FROM json_each(?)) WHERE '
              '$songFileKey IN (SELECT k FROM backup_song_keys) OR '
              '$songTagKey IN (SELECT k FROM backup_song_keys)',
              variables: [Variable(jsonEncode(songs))],
            )
            .get();
        named.addAll([for (final row in copies) row.read<int>('id')]);
      }
    } finally {
      await _db.customStatement('DROP TABLE temp.backup_song_keys');
    }
  }

  /// What the keys of a song are made of, for the songs of the music folders
  /// [where] takes, with the values their lines carry.
  Future<List<BackupLine>> _songsByFileAndTags(
    String where,
    List<int> arguments,
  ) async {
    final rows = await _query(
      'SELECT t.id, t.uid, t.locator, t.rel_path, t.size_bytes, t.title, '
      't.artist, t.album, EXISTS (SELECT 1 FROM track_edits AS e '
      'WHERE e.track_uid = t.uid) AS edited FROM tracks AS t '
      'CROSS JOIN sources AS c ON c.id = t.source_id '
      "AND c.kind = '${SourceKind.local}' WHERE $where",
      arguments,
    );
    final edits = await readTrackEditsByUids(_db, [
      for (final row in rows)
        if (row['edited'] == 1) row['uid']! as String,
    ]);
    return [
      for (final row in rows)
        if (edits[row['uid']] case final edit?)
          _originals({...row}, edit)
        else
          row,
    ];
  }

  /// The rows of [select], [batchRows] at a time by rowid.
  Stream<List<BackupLine>> _pages(
    BackupPart part,
    String select,
    String? condition,
  ) async* {
    final where = condition == null ? '' : ' AND $condition';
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

  /// The last key of the next batch of [table], null past the end: at most
  /// [batchRows] rows, and for long texts at most [batchBytes] of them.
  Future<int?> _rangeEnd(BackupPart part, String table, int after) async {
    final columns = _longColumns[part];
    final size =
        // Bytes, without loading the text.
        columns?.map((c) => 'coalesce(octet_length("$c"), 0)').join(' + ') ??
        '0';
    final rows = await _query(
      'SELECT rowid AS id, $size AS size FROM "$table" '
      'WHERE rowid > ? ORDER BY rowid LIMIT ?',
      [after, columns == null ? batchRows : min(batchRows, _measuredRows)],
    );
    int? end;
    var total = 0;
    for (final row in rows) {
      total += row['size']! as int;
      if (end != null && total > batchBytes) break;
      end = row['id']! as int;
    }
    return end;
  }

  Future<List<BackupLine>> _query(String sql, List<int> arguments) async {
    final rows = await _db
        .customSelect(sql, variables: [for (final a in arguments) Variable(a)])
        .get();
    return [for (final row in rows) row.data];
  }

  /// `SELECT … FROM` of a part. Keys starting with `_` are for this class and
  /// never reach the file.
  String _select(BackupPart part, String base, [List<String> more = const []]) {
    final fields = <String>['t.rowid AS "_at"', ...more];
    final joins = StringBuffer();
    var n = 0;
    for (final MapEntry(key: table, value: declared) in backupTables.entries) {
      final columns = declared.columns[part];
      // A list has many rows per song: read apart, by [_nameLists].
      if (columns == null || backupListTables.contains(table)) continue;
      var alias = 't';
      if (table != base) {
        // A part may have several base tables, each read on its own.
        final side = _sideTables[table];
        if (side?.base != base) continue;
        alias = 'j${n++}';
        joins.write(
          ' LEFT JOIN "$table" AS $alias ON $alias."${side!.key}" = t.id',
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
    if (part == BackupPart.libraryTracks || part == BackupPart.trackUser) {
      // The part is a list of songs: each row names itself.
      fields
        ..add('t.uid AS "track"')
        ..add('t.id AS "_track_id"');
    }
    if (part == BackupPart.trackEdits) {
      // Keyed by the uid of the song, not its number.
      fields.add('s.id AS "_track_id"');
      joins.write(' CROSS JOIN tracks AS s ON s.uid = t.track_uid');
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
      if (part == BackupPart.installed) {
        lines.add(_installedLine(line, row['_manifest']));
        continue;
      }
      if (part == BackupPart.savedItems) {
        line['snapshot_json'] = _snapshot(line['snapshot_json']! as String);
      }
      // The one value of these parts a plugin chooses.
      if (part == BackupPart.lyricsPins || part == BackupPart.lyricsRejects) {
        line['remote_id'] = shareableLink(line['remote_id']! as String);
      }
      if (part == BackupPart.plays) {
        if (line['context_ref'] case final String ref) {
          final portable = await _portableKey(ref);
          if (portable == null) {
            // Only where it was started from is lost, never the play.
            line.remove('context_ref');
          } else {
            line['context_ref'] = portable;
          }
        }
      }
      if (part == BackupPart.customCovers) {
        final kind = line['kind']! as String;
        final key = line['item_key']! as String;
        final itemKey = switch (kind) {
          CustomCoverKinds.playlist => key,
          CustomCoverKinds.album ||
          CustomCoverKinds.artist => await _portableKey(key),
          // Its key may hold a number of this device, and the songs and
          // sources it names must go into the file.
          _ => throw StateError('declare how a "$kind" cover key is written'),
        };
        if (itemKey == null) {
          dropped++;
          continue;
        }
        line['item_key'] = itemKey;
      }
      if (part == BackupPart.tracks) {
        _extraTags(line);
        final edit = edits[line['uid']];
        if (edit != null) _originals(line, edit);
        // An id the app made up is not a MusicBrainz id.
        if (line['mb_album_id'] case final String id
            when id.startsWith(appAlbumIdPrefix)) {
          line.remove('mb_album_id');
        }
      }
      lines.add(line);
    }
    return lines;
  }

  /// The key of a Various Artists album holds the number of a source of this
  /// device: the file holds its uid there, and the source goes with it. Null
  /// when there is no such source; any other text comes back as it is.
  Future<String?> _portableKey(String key) async {
    final raw = decodeKey(key);
    final scope = raw == null ? null : _vaScope.firstMatch(raw);
    if (scope == null) return key;
    final id = int.parse(scope[1]!);
    if (!_sourceUids.containsKey(id)) {
      final rows = await _query('SELECT uid FROM sources WHERE id = ?', [id]);
      _sourceUids[id] = rows.isEmpty ? null : rows.single['uid'];
    }
    final uid = _sourceUids[id];
    if (uid == null) return null;
    (_named['sources'] ??= {}).add(id);
    return encodeKey(
      raw!.replaceRange(scope.start, scope.end, '$vaAlbumArtistPrefix$uid/'),
    );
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

/// A line of the installed lists, as it goes into a file without a password.
BackupLine _installedLine(BackupLine line, Object? manifest) {
  // A shared link may hold a token anywhere: of a link install the host stays.
  final fromLink =
      line['type'] == 'plugin' && line['origin'] == PluginOriginValues.link;
  for (final field in const ['url', 'repo_url', 'origin_label']) {
    if (line[field] case final String value) {
      line[field] = fromLink && field == 'origin_label'
          ? linkHost(value)
          : shareableLink(value);
    }
  }
  if (manifest is String) {
    if (_object(manifest)?['name'] case final String name) line['name'] = name;
  }
  return line;
}

/// The source number inside a Various Artists key, see `vaAlbumScope`.
final _vaScope = RegExp('^$vaAlbumArtistPrefix(\\d+)/');

Map<String, Object?>? _object(String raw) {
  try {
    final decoded = jsonDecode(raw);
    return decoded is Map<String, Object?> ? decoded : null;
  } on FormatException {
    return null;
  }
}

/// The snapshot without the id of a pending "remove" action of this session.
Object _snapshot(String raw) {
  final object = _object(raw);
  if (object == null) return '{}';
  object.remove('_unsave');
  try {
    return jsonEncode(object);
  } on JsonUnsupportedObjectError {
    // Left as it is: the writer cannot encode the line either, and counts it.
    return object;
  }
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

/// The title, artist and album [source] gives the song at [locator], as the
/// columns of a song without edits hold them.
({String title, String? artist, String? album}) originalNames(
  TrackSource source,
  String locator,
) => (
  title:
      (source.titleFromFilename ? null : source.title) ?? fileStemOf(locator),
  artist: source.artistText ?? _joined(source.artists),
  album: source.album,
);

String? _joined(List<String> names) => names.isEmpty ? null : names.join('; ');

/// An edited song's row holds the edited values; matching on another device,
/// and undoing the edit, need those of the file or source. Every field a user
/// can edit comes from there, or the line says `edited: true`.
///
/// `raw_names: true` marks lists that are tag values, still to be split the
/// way a tag read splits them.
BackupLine _originals(BackupLine line, StoredTrackEdit edit) {
  final source = edit is UsableTrackEdit ? edit.source : null;
  if (edit is! UsableTrackEdit || source == null) {
    line['edited'] = true;
    return line;
  }
  List<String>? listed(List<String> names) => names.isEmpty ? null : names;
  String? sorted(String? tag) => tag == null ? null : sortForm(tag);
  // As the row builder derives each column from the tags.
  final (:title, :artist, :album) = originalNames(
    source,
    line['locator']! as String,
  );
  // A plugin names no album artist: the app then takes the first artist.
  final fromPlugin = edit.sourceKind == TrackEditSourceKind.plugin;
  final albumArtists =
      fromPlugin &&
          source.albumArtists.isEmpty &&
          groupKey(source.album ?? '').isNotEmpty
      ? source.artists.take(1).toList()
      : source.albumArtists;
  final tagLanguage = languageKey(source.languageTag);
  final detected = languageKey(source.detectedLanguage);
  final originals = <String, Object?>{
    'title': title,
    'title_sort': sortForm(source.titleSort ?? title),
    'artist': artist,
    'artist_sort': sorted(source.artistSort),
    'album': album,
    'album_sort': sorted(source.albumSort),
    'album_artist': _joined(source.albumArtists),
    'genre': _joined(source.genres),
    'composer': _joined(source.composers),
    'language': tagLanguage ?? detected,
    'language_detected': tagLanguage == null && detected != null ? 1 : 0,
    'track_no': source.trackNo,
    'track_total': source.trackTotal,
    'disc_no': source.discNo,
    'disc_total': source.discTotal,
    'year': source.year,
    'compilation': switch (source.compilation) {
      null => null,
      true => 1,
      false => 0,
    },
    'release_type': normalizeReleaseType(source.releaseTypes),
    'mb_album_id': source.mbAlbumId,
    'comment': source.comment,
    'artists': listed(source.artists),
    'album_artists': listed(albumArtists),
    'genres': listed(source.genres),
    'composers': listed(source.composers),
  };
  for (final MapEntry(:key, :value) in originals.entries) {
    if (value == null) {
      line.remove(key);
    } else {
      line[key] = value;
    }
  }
  // Loudness cannot be edited and a server may have filled it in: it stays.
  final extra = {
    ...?line.remove('extra_tags') as Map<String, Object?>?,
    'releaseDate': source.releaseDate,
    'description': source.description,
  }..removeWhere((_, value) => value == null);
  if (extra.isNotEmpty) line['extra_tags'] = extra;
  const lists = ['artists', 'album_artists', 'genres', 'composers'];
  // A plugin sends its names already apart.
  if (!fromPlugin && lists.any(line.containsKey)) {
    line['raw_names'] = true;
  }
  return line;
}
