/// Which column of which table goes into the backup file. The writer builds its
/// queries from this table, so there is no second list. A test fails for any
/// column that is not named here.
///
/// The field name in the file is the column name, except for [backupReferences]
/// and [backupFieldRenames]. A NULL value leaves the field out.
library;

import 'backup_format.dart';

/// The columns of one table: exported ones by part, the others by reason.
class BackupTable {
  const BackupTable({required this.columns, this.omitted = const {}});

  final Map<BackupPart, List<String>> columns;

  /// Reason to columns that never go into the file.
  final Map<String, List<String>> omitted;
}

/// A numeric key and what replaces it: the `uid` of the row it points to.
const backupReferences = <String, ({String table, String field})>{
  'track_id': (table: 'tracks', field: 'track'),
  'source_id': (table: 'sources', field: 'source'),
  'origin_source_id': (table: 'sources', field: 'origin_source'),
  'playlist_id': (table: 'playlists', field: 'playlist'),
  'saved_item_id': (table: 'saved_items', field: 'item'),
};

/// Tables with one row per name of a song. Their one exported column becomes a
/// list in the line of the song, in `position` order.
const backupListTables = {
  'track_artists',
  'track_album_artists',
  'track_composers',
  'track_genres',
};

Map<String, String> get backupFieldRenames => {
  ..._renames,
  if (undoBreak == 2) 'play_log.listened_ms': 'listened',
};

const _renames = <String, String>{
  'track_artists.artist_name': 'artists',
  'track_album_artists.artist_name': 'album_artists',
  'track_composers.composer_name': 'composers',
  'track_genres.genre_name': 'genres',
  'source_mounts.root': 'mount_root',
};

/// The keys of `track_details.extra_tags` that go into the file: `online` as a
/// field of its own, the others in `extra_tags`. Any other key stays out. A
/// test fails for a key the app writes and neither list names.
List<String> get backupExtraTagKeys => [
  for (final key in _extraTagKeys)
    if (undoBreak != 29 || key != 'description') key,
];

const _extraTagKeys = [
  'releaseDate',
  'description',
  'rgTrackGain',
  'rgTrackKind',
  'rgTrackPeak',
  'rgAlbumGain',
  'rgAlbumKind',
  'rgAlbumPeak',
  'online',
];

/// Reason to keys of the blob that never go into the file.
const backupOmittedExtraTagKeys = <String, List<String>>{};

String backupFieldName(String table, String column) =>
    backupReferences[column]?.field ??
    backupFieldRenames['$table.$column'] ??
    column;

const _rowId = 'a number that means nothing on another device';
const _importStamps = 'the import writes its own';
const _scanner = 'derived from the tags or read again from the file or source';
const _liveOnly = 'only live rows are written';

Map<String, BackupTable> get backupTables => switch (undoBreak) {
  1 => _moved('play_log', BackupPart.plays, 'listened_ms', export: false),
  8 => _moved('sources', BackupPart.sources, 'config_json', export: true),
  9 => _moved('sources', BackupPart.sources, 'credential_ref', export: true),
  10 => _moved('play_log', BackupPart.plays, 'device_id', export: true),
  23 => _moved('tracks', BackupPart.tracks, 'mb_album_id', export: false),
  24 => _moved('tracks', BackupPart.tracks, 'status', export: false),
  28 => _moved('track_details', BackupPart.tracks, 'comment', export: false),
  _ => _tables,
};

/// [_tables] with one column moved into or out of the file.
Map<String, BackupTable> _moved(
  String table,
  BackupPart part,
  String column, {
  required bool export,
}) {
  final old = _tables[table]!;
  return {
    ..._tables,
    table: BackupTable(
      columns: {
        for (final e in old.columns.entries)
          e.key: [
            for (final c in e.value)
              if (c != column) c,
            if (export && e.key == part) column,
          ],
      },
      omitted: {
        for (final e in old.omitted.entries)
          e.key: [
            for (final c in e.value)
              if (c != column) c,
          ],
        if (!export) 'undo check': [column],
      },
    ),
  };
}

const _tables = <String, BackupTable>{
  'sources': BackupTable(
    columns: {
      BackupPart.sources: [
        'uid',
        'kind',
        'name',
        'account',
        'root',
        'deleted_at',
      ],
    },
    omitted: {
      _rowId: ['id'],
      'secret: holds the login': ['config_json'],
      'secret: names the keyring entry of the login': ['credential_ref'],
      _importStamps: ['added_at', 'updated_at'],
    },
  ),
  'source_mounts': BackupTable(
    columns: {
      BackupPart.sources: ['root'],
    },
    omitted: {
      'the key that joins it to its source': ['source_id'],
      'state of this device': [
        'bookmark',
        'enabled',
        'scan_cursor',
        'last_scan_at',
        'added_at',
      ],
    },
  ),
  'tracks': BackupTable(
    columns: {
      BackupPart.tracks: [
        'uid',
        'source_id',
        'locator',
        'rel_path',
        'size_bytes',
        'duration_ms',
        'title',
        'artist',
        'album',
        'album_artist',
        'genre',
        'composer',
        'language',
        'track_no',
        'disc_no',
        'year',
        'cover_url',
        'web_url',
        // A song of a removed source or plugin has no file to read these
        // from again.
        'title_sort',
        'artist_sort',
        'album_sort',
        'language_detected',
        'track_total',
        'disc_total',
        'compilation',
        'release_type',
        'mb_album_id',
        'bitrate',
        'sample_rate',
        'bit_depth',
        'channels',
        'codec',
        'added_at',
        // Tells a song whose file is gone, which no scan will find again,
        // from a hidden or an online one.
        'status',
        'missing_since',
      ],
      BackupPart.libraryTracks: ['added_at'],
      BackupPart.trackUser: [
        'rating',
        'rating_updated_at',
        'lyrics_offset_ms',
        'lyrics_offset_updated_at',
        'excluded_at',
      ],
    },
    omitted: {
      _rowId: ['id'],
      _scanner: [
        'revision',
        'mtime_ms',
        'start_ms',
        'end_ms',
        'song_key',
        'title_search',
        'album_display_artist',
        'artist_search',
        'album_search',
        'album_artist_search',
        'genre_search',
        'composer_search',
        'album_artist_key',
        'album_title_key',
        'cover_key',
        'album_base_artist_key',
        'album_base_title_key',
        'name_key',
      ],
      'scan state of this device': [
        'tags_version',
        'keys_version',
        'cover_scan_version',
        'lyrics_version',
        'scan_error',
        'cover_error',
        'dup_hidden',
        'lib',
        'updated_at',
      ],
      'the library_tracks part is the list of these songs': ['in_library'],
    },
  ),
  'track_details': BackupTable(
    columns: {
      BackupPart.tracks: ['extra_tags', 'comment'],
    },
    omitted: {
      'the key that joins it to its track': ['track_id'],
      _scanner: ['lrc_locator', 'lrc_revision'],
    },
  ),
  // The names as the app split them. The text in `tracks` cannot give them
  // back: a plugin's names are never split, and a name may hold a separator.
  'track_artists': BackupTable(
    columns: {
      BackupPart.tracks: ['artist_name'],
    },
    omitted: {
      'the key that joins it to its track': ['track_id'],
      'computed from the name': ['artist_key'],
      'the order of the list says it': ['position'],
    },
  ),
  'track_album_artists': BackupTable(
    columns: {
      BackupPart.tracks: ['artist_name'],
    },
    omitted: {
      'the key that joins it to its track': ['track_id'],
      'computed from the name': ['artist_key'],
      'the order of the list says it': ['position'],
    },
  ),
  'track_composers': BackupTable(
    columns: {
      BackupPart.tracks: ['composer_name'],
    },
    omitted: {
      'the key that joins it to its track': ['track_id'],
      'computed from the name': ['composer_key'],
      'the order of the list says it': ['position'],
    },
  ),
  'track_genres': BackupTable(
    columns: {
      BackupPart.tracks: ['genre_name'],
    },
    omitted: {
      'the key that joins it to its track': ['track_id'],
      'computed from the name': ['genre_key'],
      'the order of the list says it': ['position'],
    },
  ),
  'play_log': BackupTable(
    columns: {
      BackupPart.plays: [
        'uid',
        'track_id',
        'played_at',
        'listened_ms',
        'context_kind',
        'context_ref',
        'skipped',
      ],
    },
    omitted: {
      _rowId: ['id'],
      'identifies the device': ['device_id'],
      _importStamps: ['updated_at'],
      _liveOnly: ['deleted_at'],
    },
  ),
  'playlists': BackupTable(
    columns: {
      BackupPart.playlists: [
        'uid',
        'name',
        'name_key',
        'kind',
        'description',
        'origin_source_id',
        'origin_locator',
        'origin_revision',
        'created_at',
        'updated_at',
      ],
    },
    omitted: {
      _rowId: ['id'],
      _liveOnly: ['deleted_at'],
      'saved queues only, which stay on the device': [
        'saved_at',
        'context_kind',
        'context_ref',
        'context_label',
      ],
    },
  ),
  'playlist_entries': BackupTable(
    columns: {
      BackupPart.playlistEntries: [
        'uid',
        'playlist_id',
        'track_id',
        'sort_key',
        'added_at',
        'updated_at',
      ],
    },
    omitted: {
      _rowId: ['id'],
      _liveOnly: ['deleted_at'],
    },
  ),
  'saved_items': BackupTable(
    columns: {
      BackupPart.savedItems: [
        'uid',
        'kind',
        'source_id',
        'remote_id',
        'snapshot_json',
        'saved_at',
        'updated_at',
      ],
    },
    omitted: {
      _rowId: ['id'],
      _liveOnly: ['deleted_at'],
    },
  ),
  // Removed rows are written too: removing a song is the user's choice.
  'saved_item_tracks': BackupTable(
    columns: {
      BackupPart.savedItemTracks: [
        'saved_item_id',
        'track_id',
        'position',
        'kept',
        'added_at',
        'deleted_at',
      ],
    },
  ),
  'excluded_folders': BackupTable(
    columns: {
      BackupPart.excludedFolders: [
        'uid',
        'source_id',
        'folder_key',
        'display_path',
        'added_at',
        'updated_at',
      ],
    },
    omitted: {
      _rowId: ['id'],
      _liveOnly: ['deleted_at'],
    },
  ),
  'remote_library_folders': BackupTable(
    columns: {
      BackupPart.cloudFolders: [
        'uid',
        'source_id',
        'folder_key',
        'display_path',
        'added_at',
        'updated_at',
      ],
    },
    omitted: {
      _rowId: ['id'],
      _liveOnly: ['deleted_at'],
    },
  ),
  'track_edits': BackupTable(
    columns: {
      BackupPart.trackEdits: [
        'track_uid',
        'edits',
        'source',
        'source_kind',
        'version',
        'updated_at',
      ],
    },
  ),
  'custom_covers': BackupTable(
    columns: {
      BackupPart.customCovers: ['kind', 'item_key', 'cover_key', 'updated_at'],
    },
  ),
  'song_speeds': BackupTable(
    columns: {
      BackupPart.songSpeeds: ['track_id', 'speed_pct', 'updated_at'],
    },
  ),
  'track_lyrics_choices': BackupTable(
    columns: {
      BackupPart.trackLyricsChoices: ['track_id', 'mode', 'updated_at'],
    },
  ),
  'lyrics_pins': BackupTable(
    columns: {
      BackupPart.lyricsPins: [
        'track_id',
        'provider_id',
        'provider_name',
        'remote_id',
        'synced_text',
        'plain_text',
        'instrumental',
        'remote_duration_ms',
        'pinned_at',
        'updated_at',
      ],
    },
    omitted: {
      'computed from the track uid': ['uid'],
      'made again from the lyrics': [
        'romanized_text',
        'romanized_language',
        'ruby_json',
      ],
    },
  ),
  'lyrics_rejects': BackupTable(
    columns: {
      BackupPart.lyricsRejects: [
        'track_id',
        'provider_id',
        'remote_id',
        'content_hash',
        'rejected_at',
      ],
    },
  ),
  'track_reading_prefs': BackupTable(
    columns: {
      BackupPart.trackReadingPrefs: [
        'track_id',
        'enabled',
        'style',
        'source',
        'updated_at',
        'ai_plugin',
      ],
    },
    omitted: {
      'belongs to the install on this device': ['ai_plugin_installed_at'],
    },
  ),
  'track_translation_prefs': BackupTable(
    columns: {
      BackupPart.trackTranslationPrefs: [
        'track_id',
        'target_lang',
        'updated_at',
      ],
    },
  ),
  'ai_skills': BackupTable(
    columns: {
      BackupPart.aiGuides: [
        'name',
        'description',
        'instructions',
        'tools_json',
        'show_in_slash',
        'created_at',
        'updated_at',
      ],
    },
    omitted: {
      _rowId: ['id'],
    },
  ),
  // The installed lists name what to install again; no package content. A
  // link here may carry a token: trim it before these parts are written.
  'ai_store_skills': BackupTable(
    columns: {
      BackupPart.installed: [
        'install_id',
        'skill_id',
        'repo_url',
        'version',
        'name',
        'author',
      ],
    },
    omitted: {
      'content of the package, installed again from the repository': [
        'sha256',
        'size',
        'description',
        'instructions',
        'tools_json',
        'show_in_slash',
      ],
      _importStamps: ['installed_at', 'updated_at'],
    },
  ),
  'plugin_repos': BackupTable(
    columns: {
      BackupPart.installed: ['url', 'name', 'added_at'],
    },
    omitted: {
      _rowId: ['id'],
      'read again from the repository': [
        'catalog_json',
        'refreshed_at',
        'last_attempt_at',
        'last_error',
        'address_class',
      ],
    },
  ),
  'plugins': BackupTable(
    columns: {
      BackupPart.installed: [
        'install_id',
        'kind',
        'name',
        'author',
        'version',
        'origin',
        'repo_url',
        'repo_slug',
        'origin_label',
      ],
    },
    omitted: {
      'content of the package, which a file must never bring': [
        'api_version',
        'manifest_json',
        'package_dir',
        'package_sha256',
        'consented_hosts_json',
      ],
      _importStamps: ['installed_at', 'updated_at'],
      _liveOnly: ['removed_at'],
    },
  ),
  'skins': BackupTable(
    columns: {
      BackupPart.installed: [
        'install_id',
        'id',
        'version',
        'origin',
        'repo_url',
      ],
    },
    omitted: {
      'content of the package, which a file must never bring': [
        'parts',
        'manifest_json',
        'package_dir',
        'package_sha256',
        'size',
      ],
      _importStamps: ['installed_at', 'updated_at'],
      _liveOnly: ['removed_at'],
    },
  ),
};

/// Tables left out whole, with the reason.
const backupOmittedTables = <String, String>{
  'extension_schema': 'schema versions of this install',
  'remote_scan_nodes': 'scan cache',
  'track_search': 'search index',
  'cover_colors': 'cache',
  'play_stats': 'computed from the plays',
  'play_stats_ctl': 'internal switch of the statistics triggers',
  'online_lyrics': 'lookup cache',
  'lyrics_readings': 'cache',
  'lyrics_translations': 'cache',
  'queue_entries': 'the queue belongs to this device',
  'plugin_data':
      'plugin settings can hold API keys, script storage can hold sessions',
  'ai_conversations': 'chat text is private and no box for it exists yet',
  'ai_messages': 'chat text is private and no box for it exists yet',
};
