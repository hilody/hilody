import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:hilody/src/backup/domain/backup_columns.dart';
import 'package:hilody/src/backup/domain/backup_format.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/media/domain/library_keys.dart';

typedef Row = Map<String, Object?>;

/// The entries of a backup file, unpacked, in the order of the file.
Map<String, List<int>> unzip(File file) => {
  for (final entry in ZipDecoder().decodeBytes(file.readAsBytesSync()))
    entry.name: entry.content,
};

/// The key of a Various Artists album with the uid of its source in place of
/// the number, from [sources].
String _portableKey(String itemKey, Map<Object?, Object?> sources) {
  final raw = decodeKey(itemKey);
  if (raw == null) return itemKey;
  return encodeKey(
    raw.replaceFirstMapped(
      RegExp('va\u001F(\\d+)/'),
      (m) => 'va\u001F${sources[int.parse(m[1]!)]}/',
    ),
  );
}

/// The lines of every part, its chunks joined.
Map<String, List<Row>> readLines(File file) {
  final entries = unzip(file);
  final lines = <String, List<Row>>{};
  for (final name in entries.keys.toList()..sort()) {
    if (!name.endsWith('.ndjson')) continue;
    (lines[name.split('/').first] ??= []).addAll([
      for (final line in const LineSplitter().convert(
        utf8.decode(entries[name]!),
      ))
        jsonDecode(line) as Row,
    ]);
  }
  return lines;
}

Future<int> insertRow(AppDatabase db, String table, Row values) =>
    db.customInsert(
      'INSERT INTO $table (${values.keys.join(', ')}) '
      'VALUES (${List.filled(values.length, '?').join(', ')})',
      variables: [for (final v in values.values) Variable<Object>(v)],
    );

/// The columns of [table] that [part] carries, read back from [line].
Row _values(String table, BackupPart part, Row line) => {
  for (final column in backupTables[table]!.columns[part]!)
    column: ?line[backupFieldName(table, column)],
};

/// The parts [rebuild] writes. The importer's own round trips cover the others.
const rebuiltParts = {'custom_covers', 'ai_guides', 'installed'};

/// Inserts the lines of [rebuiltParts] into an empty database: a stand-in for
/// the parts the importer does not take yet.
Future<void> rebuild(AppDatabase db, Map<String, List<Row>> lines) async {
  for (final line in lines[BackupPart.customCovers.folder] ?? const <Row>[]) {
    // Such a cover needs its playlist.
    if (line['kind'] == 'playlist') {
      await insertRow(db, 'playlists', {
        'uid': line['item_key'],
        'name': 'P',
        'created_at': 1,
        'updated_at': 1,
      });
    }
    await insertRow(
      db,
      'custom_covers',
      _values('custom_covers', BackupPart.customCovers, line),
    );
  }
  for (final line in lines[BackupPart.aiGuides.folder] ?? const <Row>[]) {
    // The others are settings, not rows.
    if (line.containsKey('key')) continue;
    await insertRow(
      db,
      'ai_skills',
      _values('ai_skills', BackupPart.aiGuides, line),
    );
  }
  for (final line in lines[BackupPart.installed.folder] ?? const <Row>[]) {
    final (table, filler) = switch (line['type']) {
      'plugin' => (
        'plugins',
        <String, Object?>{
          'api_version': 1,
          'manifest_json': '{}',
          'package_sha256': 'x',
          'consented_hosts_json': '[]',
          'installed_at': 0,
          'updated_at': 0,
        },
      ),
      'skin' => (
        'skins',
        <String, Object?>{
          'parts': '[]',
          'manifest_json': '{}',
          'package_sha256': 'x',
          'size': 1,
          'installed_at': 0,
          'updated_at': 0,
        },
      ),
      'skill' => (
        'ai_store_skills',
        <String, Object?>{
          'sha256': 'x',
          'size': 1,
          'description': '',
          'instructions': '',
          'tools_json': '[]',
          'installed_at': 0,
          'updated_at': 0,
        },
      ),
      _ => ('plugin_repos', <String, Object?>{'address_class': 'public'}),
    };
    await insertRow(db, table, {
      ...filler,
      ..._values(table, BackupPart.installed, line),
    });
  }
}

/// Part folder to row identity to the exported columns of that row, numeric
/// keys as uids.
Future<Map<String, Map<String, Row>>> dump(AppDatabase db) async {
  Future<List<Row>> all(String sql) async => [
    for (final row in await db.customSelect(sql).get()) row.data,
  ];
  final uids = <String, Map<Object?, Object?>>{};
  for (final table in ['sources', 'tracks', 'playlists', 'saved_items']) {
    uids[table] = {
      for (final row in await all('SELECT id, uid FROM $table'))
        row['id']: row['uid'],
    };
  }
  final mounts = {
    for (final row in await all('SELECT source_id, root FROM source_mounts'))
      row['source_id']: row['root'],
  };
  final details = {
    for (final row in await all(
      'SELECT track_id, extra_tags, comment FROM track_details',
    ))
      row['track_id']: row,
  };

  // Field to track id to names.
  final lists = <String, Map<Object?, List<Object?>>>{};
  for (final table in backupListTables) {
    final column = backupTables[table]!.columns[BackupPart.tracks]!.single;
    final byTrack = lists[backupFieldName(table, column)] = {};
    for (final row in await all(
      'SELECT track_id, $column AS name FROM $table '
      'ORDER BY track_id, position',
    )) {
      (byTrack[row['track_id']] ??= []).add(row['name']);
    }
  }

  String song(Row row) => uids['tracks']![row['track_id']]! as String;

  Future<Map<String, Row>> part(
    BackupPart part,
    String table, {
    String where = '1',
    String Function(Row row)? identity,
  }) async {
    final out = <String, Row>{};
    for (final row in await all('SELECT * FROM $table WHERE $where')) {
      final values = <String, Object?>{
        for (final column in backupTables[table]!.columns[part]!)
          column: backupReferences[column] == null
              ? row[column]
              : uids[backupReferences[column]!.table]![row[column]],
      };
      if (part == BackupPart.sources) values['mount_root'] = mounts[row['id']];
      if (part == BackupPart.tracks) {
        final blob = details[row['id']]?['extra_tags'] as String?;
        final extra = blob == null
            ? const <String, Object?>{}
            : jsonDecode(blob);
        values['extra_tags'] = {
          for (final key in backupExtraTagKeys) key: (extra as Row)[key],
        };
        values['comment'] = details[row['id']]?['comment'];
        for (final MapEntry(:key, :value) in lists.entries) {
          values[key] = value[row['id']];
        }
      }
      if (part == BackupPart.savedItems) {
        values['snapshot_json'] = jsonEncode(
          (jsonDecode(row['snapshot_json']! as String) as Row)
            ..remove('_unsave'),
        );
      }
      if (part == BackupPart.customCovers) {
        values['item_key'] = _portableKey(
          row['item_key']! as String,
          uids['sources']!,
        );
      }
      // The file holds the host of an install link only; its line is checked.
      if (values['origin'] == 'link') values.remove('origin_label');
      out[identity?.call(row) ?? row['uid']! as String] = values;
    }
    return out;
  }

  Future<Map<String, Row>> installed() async => {
    for (final (table, id, where) in const [
      ('plugins', 'install_id', 'removed_at IS NULL'),
      ('skins', 'install_id', 'removed_at IS NULL'),
      ('ai_store_skills', 'install_id', '1'),
      ('plugin_repos', 'url', '1'),
    ])
      ...await part(
        BackupPart.installed,
        table,
        where: where,
        identity: (row) => row[id]! as String,
      ),
  };

  return {
    'cloud_folders': await part(
      BackupPart.cloudFolders,
      'remote_library_folders',
      where: 'deleted_at IS NULL',
    ),
    'ai_guides': await part(
      BackupPart.aiGuides,
      'ai_skills',
      identity: (row) => row['name']! as String,
    ),
    'installed': await installed(),
    'sources': await part(BackupPart.sources, 'sources'),
    'tracks': await part(BackupPart.tracks, 'tracks'),
    'library_tracks': await part(
      BackupPart.libraryTracks,
      'tracks',
      where: 'in_library = 1',
    ),
    'playlists': await part(BackupPart.playlists, 'playlists'),
    'playlist_entries': await part(
      BackupPart.playlistEntries,
      'playlist_entries',
    ),
    'saved_items': await part(BackupPart.savedItems, 'saved_items'),
    'saved_item_tracks': await part(
      BackupPart.savedItemTracks,
      'saved_item_tracks',
      identity: (row) =>
          '${uids['saved_items']![row['saved_item_id']]} '
          '${uids['tracks']![row['track_id']]}',
    ),
    'plays': await part(BackupPart.plays, 'play_log'),
    'song_speeds': await part(
      BackupPart.songSpeeds,
      'song_speeds',
      identity: song,
    ),
    'track_lyrics_choices': await part(
      BackupPart.trackLyricsChoices,
      'track_lyrics_choices',
      identity: song,
    ),
    'lyrics_pins': await part(
      BackupPart.lyricsPins,
      'lyrics_pins',
      identity: song,
    ),
    'lyrics_rejects': await part(
      BackupPart.lyricsRejects,
      'lyrics_rejects',
      identity: (row) =>
          '${song(row)} ${row['provider_id']} ${row['remote_id']}',
    ),
    'track_reading_prefs': await part(
      BackupPart.trackReadingPrefs,
      'track_reading_prefs',
      identity: song,
    ),
    'track_translation_prefs': await part(
      BackupPart.trackTranslationPrefs,
      'track_translation_prefs',
      identity: song,
    ),
    'custom_covers': await part(
      BackupPart.customCovers,
      'custom_covers',
      where: "item_key <> 'pl-queue'",
      identity: (row) => '${row['kind']} ${row['updated_at']}',
    ),
    'excluded_folders': await part(
      BackupPart.excludedFolders,
      'excluded_folders',
      where: 'deleted_at IS NULL',
    ),
    'track_edits': await part(
      BackupPart.trackEdits,
      'track_edits',
      where: 'track_uid IN (SELECT uid FROM tracks)',
      identity: (row) => row['track_uid']! as String,
    ),
    'track_user': await part(
      BackupPart.trackUser,
      'tracks',
      where:
          'rating_updated_at IS NOT NULL OR lyrics_offset_ms <> 0 '
          'OR excluded_at IS NOT NULL',
    ),
  };
}
