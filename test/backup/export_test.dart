import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/backup/data/backup_exporter.dart';
import 'package:hilody/src/backup/data/backup_file_reader.dart';
import 'package:hilody/src/backup/data/backup_reader.dart';
import 'package:hilody/src/backup/domain/backup_columns.dart';
import 'package:hilody/src/backup/domain/backup_format.dart';
import 'package:hilody/src/backup/domain/backup_settings.dart';
import 'package:hilody/src/backup/domain/shareable_link.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/tables/library_cover_tables.dart';
import 'package:hilody/src/library/data/edits/track_edits_store.dart';
import 'package:hilody/src/library/domain/tags/track_edits.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/plugins/domain/package/zip_directory_scan.dart';

import '../database/support/test_db.dart';
import '../support/memory_settings_store.dart';
import 'support/rebuild.dart';
import 'support/settings_samples.dart';

const _configMarker = 'MARKER-CONFIG';
const _keyringMarker = 'MARKER-KEYRING';
const _deviceMarker = 'MARKER-DEVICE';
const _extraMarker = 'MARKER-EXTRA';

const _coverA = 'aa/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _coverB = 'bb/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const _imageA = [0xff, 0xd8, 0xff, 1, 2, 3];
const _imageB = [0xff, 0xd8, 0xff, 9];

/// A Various Artists album of the folder of a source.
String _vaAlbum(Object source) =>
    encodeKey('\u001Fva\u001F$source/0a1b2c3d\u0000hits');

final Map<String, SettingSample> _samples = settingSamples();

/// The line of one stored sample; two keys keep a part of their value on the
/// device.
Row _setting(String key) => {
  'key': key,
  'value': switch (key) {
    'online.sources' => {
      'pins': ['plugin-a'],
    },
    'lyrics.reading.ai_plugin' => {'id': 'plugin-a'},
    _ => _samples[key]!.stored,
  },
};

const _repo = 'https://repo.example/catalog.json';

/// The lines [_fill] must give. Written by hand, never read from the writer.
final Map<String, List<Row>> _expected = {
  'cloud_folders': [
    {
      'uid': 'rf-1',
      'source': 'src-nas',
      'folder_key': 'albums',
      'display_path': 'Albums',
      'added_at': 8600,
      'updated_at': 8700,
    },
  ],
  'settings': [
    for (final key in _samples.keys)
      if (key != 'ai.instructions' && key != 'ai.prompts') _setting(key),
  ],
  'ai_guides': [
    _setting('ai.instructions'),
    _setting('ai.prompts'),
    {
      'name': 'Focus',
      'description': 'Calm songs',
      'instructions': 'Play calm',
      'tools_json': '["search"]',
      'show_in_slash': 0,
      'created_at': 8800,
      'updated_at': 8900,
    },
  ],
  'installed': [
    {
      'type': 'plugin',
      'install_id': 'plugin-a',
      'kind': 'lyrics',
      'name': 'Lyr',
      'author': 'Ann',
      'version': 3,
      'origin': 'repo',
      'repo_url': _repo,
      'repo_slug': 'lyr',
    },
    {
      'type': 'plugin',
      'install_id': 'plugin-b',
      'kind': 'streaming',
      'name': 'Tube',
      'version': 1,
      'origin': 'file',
      'origin_label': 'tube.zip',
    },
    // From a link: the host only.
    {
      'type': 'plugin',
      'install_id': 'plugin-c',
      'kind': 'lyrics',
      'name': 'Linked',
      'author': 'Cy',
      'version': 5,
      'origin': 'link',
      'origin_label': 'share.example',
    },
    {
      'type': 'skin',
      'install_id': 'skin-a',
      'id': 'neon',
      'name': 'Neon',
      'version': 2,
      'origin': 'repo',
      'repo_url': _repo,
    },
    {
      'type': 'skill',
      'install_id': 'skill-a',
      'skill_id': 'mood',
      'repo_url': _repo,
      'version': 4,
      'name': 'Mood',
      'author': 'Bo',
    },
    {'type': 'repo', 'url': _repo, 'name': 'Repo', 'added_at': 9100},
  ],
  'sources': [
    {
      'uid': 'src-local',
      'kind': 'local',
      'name': 'Music',
      'mount_root': '/music',
    },
    {
      'uid': 'src-plugin',
      'kind': 'plugin',
      'name': 'Plug',
      'account': 'acct',
      'root': 'plugin-1',
    },
    {
      'uid': 'src-cloud',
      'kind': 'webdav',
      'name': 'NAS',
      'account': 'user',
      'root': 'https://nas.example/dav',
      'deleted_at': 5000,
    },
    {'uid': 'src-added', 'kind': 'plugin', 'name': 'Added only'},
    // Named by the key of a chosen cover alone.
    {'uid': 'src-cover', 'kind': 'local', 'name': 'Other'},
    // Accounts are listed: one with a chosen folder, one with nothing.
    {
      'uid': 'src-nas',
      'kind': 'subsonic',
      'name': 'Home server',
      'account': 'me',
      'root': 'https://music.example',
    },
    {'uid': 'src-idle', 'kind': 'webdav', 'name': 'Idle'},
  ],
  'tracks': [
    {
      'uid': 'trk-1',
      'source': 'src-local',
      'locator': 'a/one.flac',
      'rel_path': 'a/one.flac',
      'size_bytes': 123,
      'duration_ms': 200000,
      'title': 'One',
      'artist': 'Ann',
      'album': 'Alb',
      'album_artist': 'Various',
      'genre': 'Pop',
      'composer': 'Cee',
      'language': 'vi',
      'track_no': 2,
      'disc_no': 1,
      'year': 2001,
      'cover_url': 'https://img.example/c.jpg',
      'web_url': 'https://example.com/one',
      'title_sort': 'one sorted',
      'artist_sort': 'ann sorted',
      'album_sort': 'alb sorted',
      'language_detected': 1,
      'track_total': 12,
      'disc_total': 2,
      'compilation': 1,
      'release_type': 'album',
      'mb_album_id': 'mb-1',
      'bitrate': 900,
      'sample_rate': 44100,
      'bit_depth': 16,
      'channels': 2,
      'codec': 'FLAC',
      'added_at': 6000,
      'artists': ['Zed', 'Ann'],
      'album_artists': ['Various'],
      'composers': ['Cee'],
      'genres': ['Pop', 'Rock'],
      'comment': 'A note',
      'extra_tags': {
        'releaseDate': '2001-02-03',
        'description': 'About it',
        'rgTrackGain': -6.5,
        'rgTrackKind': 'rg',
        'rgTrackPeak': 0.9,
        'rgAlbumGain': -7.5,
        'rgAlbumKind': 'r128',
        'rgAlbumPeak': 0.8,
      },
      'online': {'artist': 'a-1'},
      'status': 'present',
    },
    {
      'uid': 'trk-2',
      'source': 'src-plugin',
      'locator': 'p2',
      'rel_path': 'p2',
      'title': 'Two',
      'title_sort': '',
      'language_detected': 0,
      'added_at': 7000,
      'status': 'remote',
      // One name that only looks like two.
      'artists': ['Ann, Bo'],
    },
    {
      'uid': 'trk-3',
      'source': 'src-cloud',
      'locator': 'c/three.mp3',
      'rel_path': 'c/three.mp3',
      'title': 'Three',
      'title_sort': '',
      'language_detected': 0,
      'added_at': 1,
      'status': 'missing',
      'missing_since': 4500,
    },
    {
      'uid': 'trk-4',
      'source': 'src-plugin',
      'locator': 'p4',
      'rel_path': 'p4',
      'title': 'Four',
      'title_sort': '',
      'language_detected': 0,
      'added_at': 1,
      'status': 'remote',
    },
    {
      'uid': 'trk-6',
      'source': 'src-plugin',
      'locator': 'p6',
      'rel_path': 'p6',
      'title': 'Six',
      'title_sort': '',
      'language_detected': 0,
      'added_at': 1,
      'status': 'remote',
    },
    {
      'uid': 'trk-7',
      'source': 'src-added',
      'locator': 'p7',
      'rel_path': 'p7',
      'title': 'Seven',
      'title_sort': '',
      'language_detected': 0,
      'added_at': 8000,
      'status': 'remote',
    },
    {
      'uid': 'trk-8',
      'source': 'src-local',
      'locator': 'eight.flac',
      'rel_path': 'eight.flac',
      'title': 'Eight',
      'title_sort': '',
      'language_detected': 0,
      'added_at': 1,
      'status': 'present',
      'edited': true,
    },
  ],
  'track_edits': [
    // A row of a newer app version goes into the file as it is.
    {
      'track': 'trk-8',
      'edits': '{"v":2,"title":"Mine"}',
      'source': '{"v":2,"title":"Theirs"}',
      'source_kind': 'file',
      'version': 2,
      'updated_at': 7100,
    },
  ],
  'song_speeds': [
    {'track': 'trk-1', 'speed_pct': 125, 'updated_at': 7200},
  ],
  'track_lyrics_choices': [
    {'track': 'trk-1', 'mode': 'off', 'updated_at': 7300},
  ],
  'lyrics_pins': [
    {
      'track': 'trk-1',
      'provider_id': 'prov',
      'provider_name': 'Prov',
      'remote_id': 'r-1',
      'synced_text': '[00:01.00]a',
      'plain_text': 'a',
      'instrumental': 1,
      'romanized_text': 'made',
      'romanized_language': 'ja',
      'ruby_json': '[]',
      'remote_duration_ms': 199000,
      'pinned_at': 7400,
      'updated_at': 7500,
    },
  ],
  'lyrics_rejects': [
    {
      'track': 'trk-1',
      'provider_id': 'prov',
      'remote_id': 'r-2',
      'content_hash': 'h',
      'rejected_at': 7600,
    },
  ],
  'track_reading_prefs': [
    {
      'track': 'trk-1',
      'enabled': 1,
      'style': 'pinyin',
      'source': 'auto',
      'updated_at': 7700,
      'ai_plugin': 'plugin-ai',
    },
  ],
  'track_translation_prefs': [
    {'track': 'trk-1', 'target_lang': 'vi', 'updated_at': 7800},
  ],
  'custom_covers': [
    {
      'kind': 'playlist',
      'item_key': 'pl-1',
      'cover_key': _coverA,
      'updated_at': 8300,
    },
    {
      'kind': 'album',
      'item_key': _vaAlbum('src-cover'),
      'cover_key': _coverB,
      'updated_at': 8400,
    },
    // The same picture as the playlist.
    {
      'kind': 'artist',
      'item_key': encodeKey('ann'),
      'cover_key': _coverA,
      'updated_at': 8500,
    },
  ],
  'excluded_folders': [
    {
      'uid': 'ex-1',
      'source': 'src-local',
      'folder_key': 'ringtones',
      'display_path': 'Ringtones',
      'added_at': 8100,
      'updated_at': 8200,
    },
  ],
  'track_user': [
    {
      'track': 'trk-1',
      'rating': 80,
      'rating_updated_at': 6100,
      'lyrics_offset_ms': -250,
      'lyrics_offset_updated_at': 6200,
    },
    // A rating taken back.
    {'track': 'trk-2', 'rating_updated_at': 6300, 'lyrics_offset_ms': 0},
    {'track': 'trk-8', 'lyrics_offset_ms': 0, 'excluded_at': 9500},
  ],
  'library_tracks': [
    {'track': 'trk-2', 'added_at': 7000},
    {'track': 'trk-7', 'added_at': 8000},
  ],
  'playlists': [
    {
      'uid': 'pl-1',
      'name': 'Road',
      'name_key': 'road',
      'description': 'For the road',
      'origin_source': 'src-local',
      'origin_locator': 'road.m3u',
      'origin_revision': 'r1',
      'created_at': 100,
      'updated_at': 200,
    },
    {
      'uid': 'favorites',
      'name': 'Favorites',
      'kind': 'favorites',
      'description': '',
      'created_at': 110,
      'updated_at': 210,
    },
  ],
  'playlist_entries': [
    {
      'uid': 'pe-1',
      'playlist': 'pl-1',
      'track': 'trk-1',
      'sort_key': 'a0',
      'added_at': 10,
      'updated_at': 11,
    },
    {
      'uid': 'pe-2',
      'playlist': 'favorites',
      'track': 'trk-3',
      'sort_key': 'a0',
      'added_at': 20,
      'updated_at': 21,
    },
    {
      'uid': 'pe-3',
      'playlist': 'pl-1',
      'track': 'trk-2',
      'sort_key': 'a1',
      'added_at': 30,
      'updated_at': 31,
    },
  ],
  'saved_items': [
    {
      'uid': 'saved-1',
      'kind': 'album',
      'source': 'src-plugin',
      'remote_id': 'alb-9',
      'snapshot_json': '{"title":"An album"}',
      'saved_at': 300,
      'updated_at': 301,
    },
  ],
  'saved_item_tracks': [
    {
      'item': 'saved-1',
      'track': 'trk-2',
      'position': 1,
      'kept': 1,
      'added_at': 302,
    },
    {
      'item': 'saved-1',
      'track': 'trk-6',
      'position': 2,
      'kept': 0,
      'added_at': 303,
      'deleted_at': 304,
    },
  ],
  'plays': [
    {
      'uid': 'play-1',
      'track': 'trk-1',
      'played_at': 1000,
      'listened_ms': 900,
      'context_kind': 'album',
      'context_ref': 'key-1',
      'skipped': 0,
    },
    {'uid': 'play-2', 'track': 'trk-4', 'played_at': 2000, 'skipped': 1},
    {'uid': 'play-3', 'track': 'trk-3', 'played_at': 3000, 'skipped': 0},
  ],
};

/// The parts other boxes than `edits` bring, apart from the songs.
const _otherBoxes = {
  'cloud_folders',
  'settings',
  'ai_guides',
  'installed',
  'playlists',
  'playlist_entries',
  'library_tracks',
  'saved_items',
  'saved_item_tracks',
  'plays',
};

/// The list of `installed` lines each table gives.
const _installedType = {
  'plugins': 'plugin',
  'skins': 'skin',
  'ai_store_skills': 'skill',
  'plugin_repos': 'repo',
};

/// What the settings box adds to the database, with rows that must stay out: a
/// removed folder, plugin and skin, and a removed account.
Future<void> _fillSettingsBox(AppDatabase db) async {
  Future<int> account(String uid, String kind, String name, Row more) =>
      insertRow(db, 'sources', {
        'uid': uid,
        'kind': kind,
        'name': name,
        'added_at': 1,
        'updated_at': 1,
        ...more,
      });
  final nas = await account('src-nas', 'subsonic', 'Home server', {
    'account': 'me',
    'root': 'https://music.example',
    'config_json': '{"auth":"$_configMarker"}',
    'credential_ref': _keyringMarker,
  });
  await account('src-idle', 'webdav', 'Idle', const {});
  final left = await account('src-left', 'webdav', 'Left', const {
    'deleted_at': 2,
  });
  for (final (uid, sourceId, key, deletedAt) in [
    ('rf-1', nas, 'albums', null),
    ('rf-gone', nas, 'old', 1),
    ('rf-left', left, 'left', null),
  ]) {
    await insertRow(db, 'remote_library_folders', {
      'uid': uid,
      'source_id': sourceId,
      'folder_key': key,
      'display_path': 'Albums',
      'added_at': 8600,
      'updated_at': 8700,
      'deleted_at': deletedAt,
    });
  }
  await insertRow(db, 'ai_skills', {
    'name': 'Focus',
    'description': 'Calm songs',
    'instructions': 'Play calm',
    'tools_json': '["search"]',
    'show_in_slash': 0,
    'created_at': 8800,
    'updated_at': 8900,
  });

  Future<void> plugin(
    String id,
    String name,
    String origin, [
    Row more = const {},
  ]) => insertRow(db, 'plugins', {
    'install_id': id,
    'kind': 'lyrics',
    'name': name,
    'version': 1,
    'api_version': 1,
    'manifest_json': '{}',
    'package_sha256': 'sum',
    'consented_hosts_json': '[]',
    'origin': origin,
    'installed_at': 1,
    'updated_at': 1,
    ...more,
  });
  await plugin('plugin-a', 'Lyr', 'repo', {
    'author': 'Ann',
    'version': 3,
    'repo_url': _repo,
    'repo_slug': 'lyr',
  });
  await plugin('plugin-b', 'Tube', 'file', {
    'kind': 'streaming',
    'origin_label': 'tube.zip',
  });
  await plugin('plugin-c', 'Linked', 'link', {
    'author': 'Cy',
    'version': 5,
    'origin_label': 'https://share.example/dl/MARKER-PATH/p.zip',
  });
  await plugin('plugin-gone', 'Gone', 'file', {
    'origin_label': 'gone.zip',
    'removed_at': 5,
  });

  for (final (installId, id, removedAt) in [
    ('skin-a', 'neon', null),
    ('skin-gone', 'old', 5),
  ]) {
    await insertRow(db, 'skins', {
      'install_id': installId,
      'id': id,
      'version': 2,
      'parts': '["seekbar"]',
      'manifest_json': '{"name":"Neon","author":"MARKER-SKIN"}',
      'package_sha256': 'sum',
      'size': 9,
      'origin': 'repo',
      'repo_url': _repo,
      'installed_at': 1,
      'updated_at': 1,
      'removed_at': removedAt,
    });
  }
  await insertRow(db, 'ai_store_skills', {
    'install_id': 'skill-a',
    'skill_id': 'mood',
    'repo_url': _repo,
    'version': 4,
    'sha256': 'MARKER-SUM',
    'size': 9,
    'name': 'Mood',
    'author': 'Bo',
    'description': 'MARKER-DESCRIPTION',
    'instructions': 'MARKER-INSTRUCTIONS',
    'tools_json': '["MARKER-TOOL"]',
    'installed_at': 1,
    'updated_at': 1,
  });
  await insertRow(db, 'plugin_repos', {
    'url': _repo,
    'name': 'Repo',
    'added_at': 9100,
    'address_class': 'public',
  });
}

/// Fills [db] with what [_expected] holds, plus rows that must stay out: a
/// saved queue, a deleted playlist, saved item, entry and play, and a song
/// nothing else names. `trk-7` is named by the Library alone.
Future<void> _fill(AppDatabase db) async {
  await _fillSettingsBox(db);
  Future<int> source(
    String uid,
    String kind,
    String name, [
    Row more = const {},
  ]) => insertRow(db, 'sources', {
    'uid': uid,
    'kind': kind,
    'name': name,
    'added_at': 1,
    'updated_at': 1,
    ...more,
  });
  final local = await source('src-local', 'local', 'Music');
  await insertRow(db, 'source_mounts', {
    'source_id': local,
    'root': '/music',
    'added_at': 1,
  });
  final plugin = await source('src-plugin', 'plugin', 'Plug', {
    'account': 'acct',
    'root': 'plugin-1',
  });
  final cloud = await source('src-cloud', 'webdav', 'NAS', {
    'account': 'user',
    'root': 'https://nas.example/dav',
    'config_json': '{"auth":"$_configMarker"}',
    'credential_ref': _keyringMarker,
    'deleted_at': 5000,
  });

  Future<int> track(
    String uid,
    int sourceId,
    String locator,
    String title, [
    Row more = const {},
  ]) => insertRow(db, 'tracks', {
    'uid': uid,
    'source_id': sourceId,
    'locator': locator,
    'rel_path': locator,
    'title': title,
    'added_at': 1,
    'updated_at': 1,
    ...more,
  });
  final t1 = await track('trk-1', local, 'a/one.flac', 'One', {
    'size_bytes': 123,
    'duration_ms': 200000,
    'artist': 'Ann',
    'album': 'Alb',
    'album_artist': 'Various',
    'genre': 'Pop',
    'composer': 'Cee',
    'language': 'vi',
    'track_no': 2,
    'disc_no': 1,
    'year': 2001,
    'cover_url': 'https://img.example/c.jpg',
    'web_url': 'https://example.com/one',
    'title_sort': 'one sorted',
    'artist_sort': 'ann sorted',
    'album_sort': 'alb sorted',
    'language_detected': 1,
    'track_total': 12,
    'disc_total': 2,
    'compilation': 1,
    'release_type': 'album',
    'mb_album_id': 'mb-1',
    'bitrate': 900,
    'sample_rate': 44100,
    'bit_depth': 16,
    'channels': 2,
    'codec': 'FLAC',
    'added_at': 6000,
  });
  await insertRow(db, 'track_details', {
    'track_id': t1,
    'comment': 'A note',
    // `secret` is a key nobody declared.
    'extra_tags': jsonEncode({
      'v': 1,
      'releaseDate': '2001-02-03',
      'description': 'About it',
      'rgTrackGain': -6.5,
      'rgTrackKind': 'rg',
      'rgTrackPeak': 0.9,
      'rgAlbumGain': -7.5,
      'rgAlbumKind': 'r128',
      'rgAlbumPeak': 0.8,
      'online': {'artist': 'a-1'},
      'secret': _extraMarker,
    }),
  });
  Future<void> names(
    String table,
    String prefix,
    int trackId,
    List<String> values,
  ) async {
    // Inserted last first: only `position` says the order.
    for (final (position, name) in values.indexed.toList().reversed) {
      await insertRow(db, table, {
        'track_id': trackId,
        '${prefix}_key': name.toLowerCase(),
        '${prefix}_name': name,
        'position': position,
      });
    }
  }

  await names('track_artists', 'artist', t1, ['Zed', 'Ann']);
  await names('track_album_artists', 'artist', t1, ['Various']);
  await names('track_composers', 'composer', t1, ['Cee']);
  await names('track_genres', 'genre', t1, ['Pop', 'Rock']);

  const remote = <String, Object?>{'status': 'remote'};
  final t2 = await track('trk-2', plugin, 'p2', 'Two', {
    ...remote,
    'in_library': 1,
    'added_at': 7000,
  });
  final t3 = await track('trk-3', cloud, 'c/three.mp3', 'Three', {
    'status': 'missing',
    'missing_since': 4500,
  });
  final t4 = await track('trk-4', plugin, 'p4', 'Four', remote);
  final t5 = await track('trk-5', local, 'five.flac', 'Five');
  final t6 = await track('trk-6', plugin, 'p6', 'Six', remote);
  await names('track_artists', 'artist', t2, ['Ann, Bo']);
  final added = await source('src-added', 'plugin', 'Added only');
  await track('trk-7', added, 'p7', 'Seven', {
    ...remote,
    'in_library': 1,
    'added_at': 8000,
  });

  Future<int> playlist(String uid, String name, Row more) =>
      insertRow(db, 'playlists', {'uid': uid, 'name': name, ...more});
  final road = await playlist('pl-1', 'Road', {
    'name_key': 'road',
    'description': 'For the road',
    'origin_source_id': local,
    'origin_locator': 'road.m3u',
    'origin_revision': 'r1',
    'created_at': 100,
    'updated_at': 200,
  });
  final favorites = await playlist('favorites', 'Favorites', {
    'kind': 'favorites',
    'created_at': 110,
    'updated_at': 210,
  });
  final queue = await playlist('pl-queue', 'Queue', {
    'kind': 'queue',
    'saved_at': 1,
    'created_at': 1,
    'updated_at': 1,
  });
  final gone = await playlist('pl-gone', 'Gone', {
    'created_at': 1,
    'updated_at': 1,
    'deleted_at': 2,
  });

  Future<int> entry(
    String uid,
    int playlistId,
    int trackId,
    String sortKey,
    int at, [
    int? deletedAt,
  ]) => insertRow(db, 'playlist_entries', {
    'uid': uid,
    'playlist_id': playlistId,
    'track_id': trackId,
    'sort_key': sortKey,
    'added_at': at,
    'updated_at': at + 1,
    'deleted_at': deletedAt,
  });
  await entry('pe-1', road, t1, 'a0', 10);
  await entry('pe-2', favorites, t3, 'a0', 20);
  await entry('pe-3', road, t2, 'a1', 30);
  await entry('pe-removed', road, t5, 'c', 40, 41);
  await entry('pe-queue', queue, t5, 'a', 50);
  await entry('pe-gone', gone, t5, 'a', 60);

  Future<int> saved(String uid, String remoteId, Row more) =>
      insertRow(db, 'saved_items', {
        'uid': uid,
        'kind': 'album',
        'source_id': plugin,
        'remote_id': remoteId,
        'saved_at': 300,
        'updated_at': 301,
        ...more,
      });
  final album = await saved('saved-1', 'alb-9', {
    'snapshot_json': '{"title":"An album","_unsave":"action"}',
  });
  final removed = await saved('saved-gone', 'alb-0', {
    'snapshot_json': '{}',
    'deleted_at': 1,
  });
  Future<int> member(int item, int trackId, Row more) => insertRow(
    db,
    'saved_item_tracks',
    {'saved_item_id': item, 'track_id': trackId, ...more},
  );
  await member(album, t2, {'position': 1, 'kept': 1, 'added_at': 302});
  await member(album, t6, {'position': 2, 'added_at': 303, 'deleted_at': 304});
  await member(removed, t5, {'position': 1, 'added_at': 1});

  Future<int> play(String uid, int trackId, int at, [Row more = const {}]) =>
      insertRow(db, 'play_log', {
        'uid': uid,
        'track_id': trackId,
        'played_at': at,
        'device_id': _deviceMarker,
        'updated_at': at,
        ...more,
      });
  await play('play-1', t1, 1000, {
    'listened_ms': 900,
    'context_kind': 'album',
    'context_ref': 'key-1',
  });
  await play('play-2', t4, 2000, {'skipped': 1});
  await play('play-3', t3, 3000);
  await play('play-gone', t5, 4000, {'deleted_at': 4001});

  // Named by the edits alone.
  await track('trk-8', local, 'eight.flac', 'Eight', {'excluded_at': 9500});
  Future<void> mine(int id, String set) =>
      db.customStatement('UPDATE tracks SET $set WHERE id = ?', [id]);
  await mine(
    t1,
    'rating = 80, rating_updated_at = 6100, lyrics_offset_ms = -250, '
    'lyrics_offset_updated_at = 6200',
  );
  await mine(t2, 'rating_updated_at = 6300');

  for (final line in [
    for (final table in const [
      'song_speeds',
      'track_lyrics_choices',
      'lyrics_pins',
      'lyrics_rejects',
      'track_reading_prefs',
      'track_translation_prefs',
    ])
      (table, _expected[table]!.single),
  ]) {
    final (table, values) = line;
    await insertRow(db, table, {
      for (final MapEntry(:key, :value) in values.entries)
        if (key != 'track') key: value,
      'track_id': t1,
      if (table == 'lyrics_pins') 'uid': 'pin-1',
      if (table == 'track_reading_prefs') 'ai_plugin_installed_at': 999,
    });
  }

  for (final (uid, key, deletedAt) in [
    ('ex-1', 'ringtones', null),
    ('ex-gone', 'alarms', 1),
  ]) {
    await insertRow(db, 'excluded_folders', {
      'uid': uid,
      'source_id': local,
      'folder_key': key,
      'display_path': 'Ringtones',
      'added_at': 8100,
      'updated_at': 8200,
      'deleted_at': deletedAt,
    });
  }

  final other = await source('src-cover', 'local', 'Other');
  Future<void> cover(String kind, String itemKey, String key, int at) =>
      insertRow(db, 'custom_covers', {
        'kind': kind,
        'item_key': itemKey,
        'cover_key': key,
        'updated_at': at,
      });
  await cover('playlist', 'pl-1', _coverA, 8300);
  await cover('playlist', 'pl-queue', _coverB, 1);
  await cover('album', _vaAlbum(other), _coverB, 8400);
  await cover('artist', encodeKey('ann'), _coverA, 8500);

  // The second row is of a song that is gone: it stays out.
  for (final uid in ['trk-8', 'trk-gone']) {
    await insertRow(db, 'track_edits', {
      'track_uid': uid,
      'edits': '{"v":2,"title":"Mine"}',
      'source': '{"v":2,"title":"Theirs"}',
      'source_kind': 'file',
      'version': 2,
      'updated_at': 7100,
    });
  }
}

/// A marker in every text column the declarations leave out, so a column that
/// starts to reach the file is caught without a line of its own here.
Future<void> _plantInLeftOut(AppDatabase db) async {
  await db.customStatement('PRAGMA foreign_keys = OFF');
  await db.customStatement('PRAGMA ignore_check_constraints = ON');
  Future<Map<String, String>> texts(String table) async => {
    for (final row in await db.customSelect('PRAGMA table_info($table)').get())
      if (const {'TEXT', 'BLOB'}.contains(row.data['type']))
        row.data['name']! as String: row.data['type']! as String,
  };

  for (final MapEntry(key: table, value: declared) in backupTables.entries) {
    final types = await texts(table);
    for (final column in declared.omitted.values.expand((c) => c)) {
      final type = types[column];
      if (type == null) continue;
      // The old value keeps the rows apart where the column is part of a key.
      final changed = await db.customUpdate(
        'UPDATE $table SET $column = CAST('
        "'MARKER-$table.$column ' || coalesce($column, random()) AS $type)",
      );
      expect(changed, isPositive, reason: 'no row to plant $table.$column');
    }
  }
  for (final table in backupOmittedTables.keys) {
    // An index of the columns of `tracks`: it holds no text of its own.
    if (table == 'track_search') continue;
    final columns = [
      for (final row
          in await db.customSelect('PRAGMA table_info($table)').get())
        (row.data['name']! as String, row.data['type']! as String),
    ];
    await db.customStatement(
      'INSERT OR REPLACE INTO $table (${columns.map((c) => c.$1).join(', ')}) '
      'VALUES (${columns.map((c) => switch (c.$2) {
        'TEXT' || 'BLOB' => "CAST('MARKER-$table.${c.$1}' AS ${c.$2})",
        _ => '1',
      }).join(', ')})',
    );
  }
}

void _image(Directory covers, String key, List<int> bytes) =>
    File('${covers.path}/covers/full/$key.jpg')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes);

class _Statements extends QueryInterceptor {
  final selects = <String>[];

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    selects.add(statement);
    return super.runSelect(executor, statement, args);
  }
}

Matcher _lines(Map<String, List<Row>> expected) => equals({
  for (final MapEntry(:key, :value) in expected.entries)
    key: unorderedEquals(value),
});

void main() {
  late AppDatabase db;
  late Directory dir;
  late File target;
  late Directory covers;
  late MemorySettingsStore store;
  final statements = _Statements();

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    statements.selects.clear();
    db = AppDatabase(
      NativeDatabase.memory(setup: configureConnection)
          .interceptWith(statements),
    );
    dir = await Directory.systemTemp.createTemp('backup_test');
    target = File('${dir.path}/backup.zip');
    covers = Directory('${dir.path}/custom_covers');
    _image(covers, _coverA, _imageA);
    _image(covers, _coverB, _imageB);
    store = MemorySettingsStore();
    for (final MapEntry(:key, :value) in _samples.entries) {
      await store.write(key, value.stored);
    }
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<BackupResult> export({
    Set<BackupChoice> choices = const {
      BackupChoice.playlists,
      BackupChoice.history,
      BackupChoice.edits,
      BackupChoice.settings,
    },
    BackupLimits limits = const BackupLimits(),
    int batchRows = 2,
  }) => exportBackup(
    db,
    target,
    choices: choices,
    appVersion: '9.9.9',
    customCovers: covers,
    settings: store,
    now: DateTime.fromMillisecondsSinceEpoch(12345),
    limits: limits,
    batchRows: batchRows,
  );

  test('the file rebuilds every exported column', () async {
    await _fill(db);
    final result = await export();

    final lines = readLines(target);
    expect(lines, _lines(_expected));
    final manifest =
        jsonDecode(utf8.decode(unzip(target)[backupManifestName]!)) as Row;
    expect(manifest, {
      'format': 'hilody-backup',
      'formatVersion': 1,
      'appVersion': '9.9.9',
      'createdAt': 12345,
      'choices': ['playlists', 'history', 'edits', 'settings'],
      'parts': manifest['parts'],
      'counts': {
        for (final MapEntry(:key, :value) in _expected.entries)
          key: value.length,
      },
      'dropped': 0,
      'random': manifest['random'],
    });
    expect(manifest['parts'], unorderedEquals(_expected.keys));
    expect(base64Decode(manifest['random']! as String), hasLength(32));
    expect(result.counts, manifest['counts']);

    // A reader gets no name twice; the unpacked map above would hide one.
    final decoder = ZipDecoder()..decodeBytes(target.readAsBytesSync());
    final names = [for (final h in decoder.directory.fileHeaders) h.filename];
    expect(names.toSet(), hasLength(names.length));

    // Each picture once, byte for byte, not compressed again.
    final images = [
      for (final entry in ZipDecoder().decodeBytes(target.readAsBytesSync()))
        if (entry.name.startsWith('covers/')) entry,
    ];
    expect(images.map((e) => e.name), [
      'covers/$_coverA.jpg',
      'covers/$_coverB.jpg',
    ]);
    expect(images.map((e) => e.content), [_imageA, _imageB]);
    expect(images.map((e) => e.compression), [
      CompressionType.none,
      CompressionType.none,
    ]);
    expect(
      _expected['custom_covers']!.map((l) => l['kind']).toSet(),
      CustomCoverKinds.values,
    );

    final copy = openTestDb();
    addTearDown(copy.close);
    await rebuild(copy, lines);
    final original = await dump(db);
    for (final MapEntry(key: part, value: rows) in (await dump(copy)).entries) {
      if (!rebuiltParts.contains(part)) continue;
      // Settings are not rows.
      final inTables = _expected[part]!.where((l) => !l.containsKey('key'));
      expect(rows, hasLength(inTables.length), reason: part);
      for (final MapEntry(key: id, value: row) in rows.entries) {
        expect(row, original[part]![id], reason: '$part $id');
      }
    }
  });

  // A new column cannot just be declared: the sample must hold a real value.
  test('every exported column has a value that is not its default', () async {
    for (final MapEntry(key: table, value: declared) in backupTables.entries) {
      final defaults = {
        for (final row
            in await db.customSelect('PRAGMA table_info($table)').get())
          row.data['name']: (row.data['dflt_value'] as String?)?.replaceAll(
            "'",
            '',
          ),
      };
      for (final MapEntry(key: part, value: columns)
          in declared.columns.entries) {
        // The installed lists share a part: each table has its own lines.
        final type = _installedType[table];
        for (final column in columns) {
          final field = backupFieldName(table, column);
          expect(
            _expected[part.folder]!
                .where((l) => l['type'] == type)
                .any(
                  (line) =>
                      line[field] != null &&
                      '${line[field]}' != defaults[column],
                ),
            isTrue,
            reason: 'add a sample value for $table.$column',
          );
        }
      }
    }
  });

  test('every exported setting has a value that is not its default', () {
    expect(_samples.keys, unorderedEquals(backupExportedSettings));
    for (final MapEntry(:key, value: sample) in _samples.entries) {
      expect(
        jsonEncode(sample.kept),
        isNot(jsonEncode(sample.unset)),
        reason: 'change the sample of $key',
      );
    }
  });

  test('the settings box alone brings its lists and accounts', () async {
    await _fill(db);
    await export(choices: {BackupChoice.settings});

    final lines = readLines(target);
    expect(
      lines.keys,
      unorderedEquals([
        'cloud_folders',
        'settings',
        'ai_guides',
        'installed',
        'sources',
      ]),
    );
    expect(
      lines['sources']!.map((l) => l['uid']),
      unorderedEquals(['src-nas', 'src-idle']),
    );
    expect(lines['ai_guides'], unorderedEquals(_expected['ai_guides']!));
  });

  test('a setting never stored has no line', () async {
    store = MemorySettingsStore();
    await export(choices: {BackupChoice.settings});

    expect(readLines(target), isEmpty);
  });

  test('no planted secret is anywhere in the file', () async {
    await _fill(db);
    // Every key that stays on the device, and keys nobody declared.
    for (final key in [
      for (final keys in backupOmittedSettings.values)
        for (final key in keys) key.replaceFirst('*', 'library'),
      'fake.unknown',
      'ai.instructions_old',
    ]) {
      await store.write(key, 'MARKER-SETTING $key');
    }
    await store.write('online.sources', {
      'used': {'MARKER-USED': 1},
      'pins': ['plugin-a'],
      'token': 'MARKER-EXTRA-HALF',
    });
    // First, so the addresses below replace what it put in their columns.
    await _plantInLeftOut(db);
    // A part of an exported setting that stays on the device.
    await store.write('lyrics.reading.ai_plugin', {
      'id': 'plugin-a',
      'installedAt': 5,
      'token': 'MARKER-EXTRA-HALF',
    });
    const address = 'https://repo.example/c.json?token=MARKER-QUERY';
    await db.customStatement(
      'UPDATE plugins SET repo_url = ? WHERE install_id = ?',
      [address, 'plugin-a'],
    );
    await db.customStatement(
      'UPDATE plugins SET origin_label = ? WHERE install_id = ?',
      [
        'https://me:MARKER-LOGIN@share.example/MARKER-PATH/p.zip?t=MARKER-T',
        'plugin-c',
      ],
    );
    // A token in the path alone: no query or login gives the link away.
    await insertRow(db, 'plugins', {
      'install_id': 'plugin-path',
      'kind': 'lyrics',
      'name': 'Shared',
      'version': 1,
      'api_version': 1,
      'manifest_json': '{}',
      'package_sha256': 'sum',
      'consented_hosts_json': '[]',
      'origin': 'link',
      'origin_label': 'https://share.example/dl/MARKER-PATH/p.zip',
      'installed_at': 1,
      'updated_at': 1,
    });
    for (final table in ['skins', 'ai_store_skills']) {
      await db.customStatement('UPDATE $table SET repo_url = ?', [address]);
    }
    await db.customStatement(
      "UPDATE plugin_repos SET url = ?, catalog_json = 'MARKER-CATALOG', "
      "last_error = 'MARKER-ERROR'",
      [address],
    );
    await export();

    final bytes = latin1.decode(target.readAsBytesSync());
    expect(bytes, isNot(contains('MARKER')));
    for (final MapEntry(:key, :value) in unzip(target).entries) {
      expect(key, isNot(contains('MARKER')));
      expect(
        utf8.decode(value, allowMalformed: true),
        isNot(contains('MARKER')),
        reason: key,
      );
    }
    // The hosts are what is left of those addresses.
    final installed = readLines(target)['installed']!;
    expect(
      [
        for (final line in installed)
          line['url'] ?? line['repo_url'] ?? line['origin_label'],
      ],
      unorderedEquals([
        'repo.example',
        'repo.example',
        'repo.example',
        'repo.example',
        'share.example',
        'share.example',
        'tube.zip',
      ]),
    );
  });

  test('every exported key of extra_tags has a sample', () {
    final line = _expected['tracks']!.first;
    final sampled = {...line['extra_tags']! as Row, 'online': line['online']};
    expect(sampled.keys, unorderedEquals(backupExtraTagKeys));
  });

  test('no secret is selected or written', () async {
    await _fill(db);
    statements.selects.clear();
    await export();

    expect(statements.selects, isNotEmpty);
    for (final sql in statements.selects) {
      expect(sql, isNot(contains('config_json')));
      expect(sql, isNot(contains('credential_ref')));
      expect(sql, isNot(contains('device_id')));
      expect(sql, isNot(contains('*')));
    }
    for (final MapEntry(:key, :value) in unzip(target).entries) {
      // The pictures are not text.
      final text = utf8.decode(value, allowMalformed: true);
      for (final marker in [
        _configMarker,
        _keyringMarker,
        _deviceMarker,
        _extraMarker,
      ]) {
        expect(text, isNot(contains(marker)), reason: key);
      }
    }
  });

  test('a box brings only its parts and what they name', () async {
    await _fill(db);
    await export(choices: {BackupChoice.history});

    final lines = readLines(target);
    expect(lines.keys, unorderedEquals(['plays', 'tracks', 'sources']));
    expect(
      lines['tracks']!.map((l) => l['uid']),
      unorderedEquals(['trk-1', 'trk-3', 'trk-4']),
    );
  });

  test('my edits alone bring their songs and sources', () async {
    await _fill(db);
    await export(choices: {BackupChoice.edits});

    final lines = readLines(target);
    expect(
      lines.keys,
      unorderedEquals([
        for (final part in _expected.keys)
          if (!_otherBoxes.contains(part)) part,
      ]),
    );
    expect(
      lines['tracks']!.map((l) => l['uid']),
      unorderedEquals(['trk-1', 'trk-2', 'trk-8']),
    );
    expect(
      lines['sources']!.map((l) => l['uid']),
      unorderedEquals(['src-local', 'src-plugin', 'src-cover']),
    );
  });

  test('a file with every box passes the zip directory scan', () async {
    await _fill(db);
    await export();

    expect(scanZipDirectory(target.readAsBytesSync()), unzip(target).length);
    expect(
      unzip(target).keys.where((n) => n.startsWith('covers/')),
      isNotEmpty,
    );
  });

  test('a reader takes every line the app writes, unchanged', () async {
    await _fill(db);
    await export();
    final reader = BackupFileReader(target);

    final summary = await reader.inspect();
    expect(summary.dropped, 0);
    expect(summary.choices, BackupChoice.values.toSet());
    expect(summary.createdAt, 12345);
    expect(summary.appVersion, '9.9.9');

    final read = <String, List<Row>>{};
    await for (final batch in reader.batches()) {
      (read[batch.part.folder] ??= []).addAll(
        (jsonDecode(batch.json) as List<Object?>).cast<Row>(),
      );
    }
    expect(read, _lines(_expected));
  });

  test('songs of removed sources keep their song and source lines', () async {
    await _fill(db);
    await db.customStatement('UPDATE sources SET deleted_at = 9000');
    await db.customStatement(
      "UPDATE tracks SET status = 'hidden' WHERE status = 'present'",
    );
    await export();

    final lines = readLines(target);
    expect(lines['plays'], hasLength(3));
    expect(lines['tracks'], hasLength(7));
    // No account is live: neither it nor its chosen folder is listed.
    expect(lines.keys, isNot(contains('cloud_folders')));
    expect(lines['sources']!.map((l) => l['deleted_at']), List.filled(5, 9000));
  });

  test('an edited song carries the values of its file', () async {
    final source = await addSource(db, uid: 'src-a');
    for (final uid in ['tagged', 'plugged', 'untitled', 'unread']) {
      final id = await addTrack(
        db,
        source,
        uid: uid,
        locator: 'x/$uid.mp3',
        title: 'Mine',
      );
      // Every column a user can change holds the edited value.
      await db.customStatement(
        "UPDATE tracks SET artist = 'Me', album = 'My album', "
        "album_artist = 'Me', genre = 'Mine', composer = 'Me', "
        "language = 'vie', track_no = 7, track_total = 7, disc_no = 7, "
        "disc_total = 7, year = 2020, mb_album_id = 'hilody:1-x' "
        'WHERE id = ?',
        [id],
      );
      await db.customStatement(
        'INSERT INTO track_details (track_id, comment, extra_tags) '
        "VALUES (?, 'My note', ?)",
        [
          id,
          jsonEncode({'v': 1, 'releaseDate': '2020', 'rgTrackGain': -3.5}),
        ],
      );
      await insertRow(db, 'track_genres', {
        'track_id': id,
        'genre_key': 'mine',
        'genre_name': 'Mine',
        'position': 0,
      });
      await addPlay(db, id, playedAt: 1);
    }
    Future<void> edit(String uid, TrackSource? tags, [String kind = 'file']) =>
        upsertTrackEdit(
          db,
          trackUid: uid,
          edits: TrackEdits({TrackEditField.title: 'Mine'}),
          source: tags,
          sourceKind: kind,
          now: 1,
        );

    await edit(
      'tagged',
      TrackSource(
        title: 'Theirs',
        artists: ['A', 'B'],
        album: 'Record',
        albumArtists: ['C'],
        genres: ['Jazz'],
        composers: ['D'],
        year: 1999,
        releaseDate: '1999-01-02',
        trackNo: 3,
        trackTotal: 9,
        discNo: 1,
        discTotal: 2,
        titleSort: 'Sorted',
        artistSort: 'Sorted artist',
        albumSort: 'Sorted album',
        languageTag: 'ja',
        comment: 'Their note',
        description: 'Their words',
        compilation: false,
        releaseTypes: ['Album', 'Live'],
        mbAlbumId: 'mb-9',
      ),
    );
    await edit(
      'plugged',
      TrackSource(
        title: 'Theirs',
        artists: ['A, B', 'C'],
        artistText: 'A, B; C',
        album: 'Their album',
      ),
      'plugin',
    );
    await edit('untitled', TrackSource());
    await edit('unread', null);
    await export(choices: {BackupChoice.history});

    final byUid = {
      for (final line in readLines(target)['tracks']!)
        line['uid']: line
          ..remove('uid')
          ..remove('source')
          ..remove('locator')
          ..remove('rel_path')
          ..remove('status')
          ..remove('added_at'),
    };
    const loudness = {'rgTrackGain': -3.5};
    expect(byUid, {
      'tagged': {
        'title': 'Theirs',
        'title_sort': sortForm('Sorted'),
        'artist': 'A; B',
        'artist_sort': sortForm('Sorted artist'),
        'album': 'Record',
        'album_sort': sortForm('Sorted album'),
        'album_artist': 'C',
        'genre': 'Jazz',
        'composer': 'D',
        'language': 'jpn',
        'language_detected': 0,
        'track_no': 3,
        'track_total': 9,
        'disc_no': 1,
        'disc_total': 2,
        'year': 1999,
        'compilation': 0,
        'release_type': 'live',
        'mb_album_id': 'mb-9',
        'comment': 'Their note',
        'extra_tags': {
          ...loudness,
          'releaseDate': '1999-01-02',
          'description': 'Their words',
        },
        'artists': ['A', 'B'],
        'album_artists': ['C'],
        'genres': ['Jazz'],
        'composers': ['D'],
        'raw_names': true,
      },
      'plugged': {
        'title': 'Theirs',
        'title_sort': sortForm('Theirs'),
        'artist': 'A, B; C',
        'album': 'Their album',
        'language_detected': 0,
        'extra_tags': loudness,
        'artists': ['A, B', 'C'],
        // As the app keeps them for a song that is not edited.
        'album_artists': ['A, B'],
      },
      'untitled': {
        'title': 'untitled',
        'title_sort': sortForm('untitled'),
        'language_detected': 0,
        'extra_tags': loudness,
      },
      'unread': {
        'title': 'Mine',
        'title_sort': '',
        'artist': 'Me',
        'album': 'My album',
        'album_artist': 'Me',
        'genre': 'Mine',
        'composer': 'Me',
        'language': 'vie',
        'language_detected': 0,
        'track_no': 7,
        'track_total': 7,
        'disc_no': 7,
        'disc_total': 7,
        'year': 2020,
        'comment': 'My note',
        'extra_tags': {...loudness, 'releaseDate': '2020'},
        'genres': ['Mine'],
        'edited': true,
      },
    });
  });

  test('a link that may carry a token keeps its host only', () async {
    for (final (value, shared) in [
      ('https://a.example/l?id=secret', 'a.example'),
      ('https://me:secret@b.example/x', 'b.example'),
      ('https://nas.local:8080/l?k=secret', 'nas.local:8080'),
      ('http://[::1]:8080/l?k=secret', '[::1]:8080'),
      ('//c.example/x#secret', 'c.example'),
      ('https://d.example/x/5', 'https://d.example/x/5'),
      ('https://e.example/@name', 'https://e.example/@name'),
      ('song?5#2', 'song?5#2'),
    ]) {
      expect(shareableLink(value), shared, reason: value);
    }
    expect(linkHost('https://nas.local:8080/dl/p.zip'), 'nas.local:8080');

    final source = await addSource(db);
    final track = await addTrack(db, source, locator: 'a');
    await db.customStatement(
      'INSERT INTO lyrics_pins (track_id, uid, provider_id, provider_name, '
      'remote_id, plain_text, pinned_at, updated_at) '
      "VALUES (?, 'u', 'p', 'P', 'https://a.example/l?k=secret', 'a', 1, 1)",
      [track],
    );
    await db.customStatement(
      'INSERT INTO lyrics_rejects (track_id, provider_id, remote_id, '
      "rejected_at) VALUES (?, 'p', 'https://b.example/l?k=secret', 1)",
      [track],
    );
    await export(choices: {BackupChoice.edits});

    final lines = readLines(target);
    expect(lines['lyrics_pins']!.single['remote_id'], 'a.example');
    expect(lines['lyrics_rejects']!.single['remote_id'], 'b.example');
  });

  test('lyrics over the line limit are left out and counted', () async {
    final source = await addSource(db);
    final track = await addTrack(db, source, locator: 'a');
    await db.customStatement(
      'INSERT INTO lyrics_pins (track_id, uid, provider_id, provider_name, '
      'remote_id, plain_text, pinned_at, updated_at) '
      "VALUES (?, 'u', 'p', 'P', 'r', ?, 1, 1)",
      [track, 'x' * 500],
    );
    final result = await export(
      choices: {BackupChoice.edits},
      limits: const BackupLimits(lineBytes: 400),
    );

    expect(result.dropped, 1);
    expect(readLines(target).containsKey('lyrics_pins'), isFalse);
  });

  test('a transliteration over the line limit goes, the lyric stays', () async {
    final source = await addSource(db);
    final track = await addTrack(db, source, locator: 'a');
    await db.customStatement(
      'INSERT INTO lyrics_pins (track_id, uid, provider_id, provider_name, '
      'remote_id, plain_text, romanized_text, romanized_language, ruby_json, '
      "pinned_at, updated_at) VALUES (?, 'u', 'p', 'P', 'r', 'words', ?, "
      "'ja', '[]', 1, 1)",
      [track, 'x' * 500],
    );
    final result = await export(
      choices: {BackupChoice.edits},
      limits: const BackupLimits(lineBytes: 400),
    );

    expect(result.dropped, 0);
    final pin = readLines(target)['lyrics_pins']!.single;
    expect(pin['plain_text'], 'words');
    expect(pin.keys.where(backupSheddableFields.contains), isEmpty);
  });

  test(
    'a play started from a Various Artists album names its source by uid',
    () async {
      final source = await addSource(db, uid: 'src-a');
      // Named by the play alone.
      final other = await addSource(db, uid: 'src-va');
      final track = await addTrack(db, source, locator: 'a');
      for (final (at, kind, ref) in [
        (1, 'album', _vaAlbum(other)),
        (2, 'album', _vaAlbum(999)),
        (3, 'artist', encodeKey('ann')),
        (4, 'folder', 'src-a:x/y'),
      ]) {
        await db.customStatement(
          'INSERT INTO play_log (uid, track_id, played_at, device_id, '
          'context_kind, context_ref, updated_at) '
          "VALUES (?, ?, ?, 'd', ?, ?, ?)",
          ['p$at', track, at, kind, ref, at],
        );
      }
      final result = await export(choices: {BackupChoice.history});

      expect(result.dropped, 0);
      final lines = readLines(target);
      expect(
        {for (final l in lines['plays']!) l['uid']: l['context_ref']},
        {
          'p1': _vaAlbum('src-va'),
          'p2': null,
          'p3': encodeKey('ann'),
          'p4': 'src-a:x/y',
        },
      );
      expect(
        lines['sources']!.map((l) => l['uid']),
        unorderedEquals(['src-a', 'src-va']),
      );
    },
  );

  test('a cover kind nobody declared stops the export', () async {
    await db.customStatement('PRAGMA ignore_check_constraints = 1');
    await db.customStatement(
      'INSERT INTO custom_covers (kind, item_key, cover_key, updated_at) '
      "VALUES ('song', 'trk-1', '$_coverA', 1)",
    );

    await expectLater(export(choices: {BackupChoice.edits}), throwsStateError);
    expect(target.existsSync(), isFalse);
  });

  test('rated songs are read a range of the table at a time', () async {
    final source = await addSource(db);
    for (var i = 0; i < 6; i++) {
      await addTrack(db, source, uid: 't$i', locator: '$i');
    }
    await db.customStatement(
      "UPDATE tracks SET rating = 1 WHERE uid IN ('t0', 't5')",
    );

    final batches = await BackupReader(
      db,
      batchRows: 2,
    ).read(BackupPart.trackUser).toList();

    expect(
      [
        for (final batch in batches) [for (final l in batch) l['track']],
      ],
      [
        ['t0'],
        <Object?>[],
        ['t5'],
      ],
    );
  });

  test('a batch of kept lyrics is bounded by size', () async {
    final source = await addSource(db);
    for (final (i, length) in [40, 40, 250, 5, 5].indexed) {
      final track = await addTrack(db, source, locator: '$i');
      await db.customStatement(
        'INSERT INTO lyrics_pins (track_id, uid, provider_id, provider_name, '
        "remote_id, plain_text, pinned_at, updated_at) "
        "VALUES (?, ?, 'p', 'P', 'r', ?, 1, 1)",
        // Two bytes a letter: the bound counts bytes.
        [track, 'u$i', 'é' * length],
      );
    }

    final batches = await BackupReader(
      db,
      batchRows: 10,
      batchBytes: 130,
    ).read(BackupPart.lyricsPins).toList();

    // Each row once; one longer than the bound goes alone.
    expect([for (final batch in batches) batch.length], [1, 1, 1, 2]);
  });

  test('a cover without a picture to take is left out and counted', () async {
    const gone = 'cc/cccccccccccccccccccccccccccccccc';
    const empty = 'dd/dddddddddddddddddddddddddddddddd';
    const large = 'ee/eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee';
    _image(covers, empty, const []);
    _image(covers, large, List.filled(5000, 7));
    // A real file that only a path, not a key, would reach.
    File('${dir.path}/secret.jpg').writeAsStringSync('MARKER-PATH');
    Future<void> cover(String kind, String itemKey, String key) =>
        db.customStatement(
          'INSERT INTO custom_covers (kind, item_key, cover_key, updated_at) '
          'VALUES (?, ?, ?, 1)',
          [kind, itemKey, key],
        );
    await cover('artist', encodeKey('a'), _coverA);
    await cover('artist', encodeKey('b'), gone);
    await cover('artist', encodeKey('c'), empty);
    await cover('artist', encodeKey('d'), large);
    await cover('artist', encodeKey('e'), '../../../secret');
    // No source has this number.
    await cover('album', _vaAlbum(999), _coverB);

    final result = await export(
      choices: {BackupChoice.edits},
      limits: const BackupLimits(entryBytes: 4000),
    );

    expect(result.dropped, 5);
    expect(result.counts['custom_covers'], 1);
    expect(readLines(target)['custom_covers']!.single['cover_key'], _coverA);
    expect(unzip(target).keys.where((name) => name.startsWith('covers/')), [
      'covers/$_coverA.jpg',
    ]);
  });

  test('an edited plugin song keeps what the plugin said', () async {
    final source = await addSource(db, uid: 'src-p');
    await addTrack(db, source, uid: 'p', locator: 'p', title: 'Mine');
    await upsertTrackEdit(
      db,
      trackUid: 'p',
      edits: TrackEdits({TrackEditField.title: 'Mine'}),
      source: TrackSource(
        title: 'Theirs',
        genres: ['Jazz'],
        composers: ['D'],
        year: 1999,
      ),
      sourceKind: 'plugin',
      now: 1,
    );
    final stored =
        (await db
                .customSelect('SELECT edits, source FROM track_edits')
                .getSingle())
            .data;
    await export(choices: {BackupChoice.edits});

    final lines = readLines(target);
    final edit = lines['track_edits']!.single;
    expect(edit['edits'], stored['edits']);
    expect(edit['source'], stored['source']);
    expect(
      (decodeTrackSource(
        edit['source']! as String,
      ) as TrackSourceDecoded).source.year,
      1999,
    );
    final song = lines['tracks']!.single;
    expect(
      [song['title'], song['genre'], song['composer'], song['year']],
      ['Theirs', 'Jazz', 'D', 1999],
    );
  });

  test('a large part is cut into chunks with every row once', () async {
    final source = await addSource(db);
    final track = await addTrack(db, source, locator: 'a');
    for (var i = 0; i < 60; i++) {
      await addPlay(db, track, playedAt: i);
    }
    await export(
      choices: {BackupChoice.history},
      limits: const BackupLimits(chunkBytes: 500),
      batchRows: 7,
    );

    final chunks = unzip(target).entries
        .where((e) => e.key.startsWith('plays/'))
        .toList();
    expect(chunks.length, greaterThan(1));
    expect(chunks.first.key, 'plays/0001.ndjson');
    for (final chunk in chunks) {
      // The chunk size plus the one line that passed it.
      expect(chunk.value.length, lessThan(700));
    }
    final uids = readLines(target)['plays']!.map((l) => l['uid']).toList();
    expect(uids, hasLength(60));
    expect(uids.toSet(), hasLength(60));
  });

  test('a line over the limit is left out and counted', () async {
    final source = await addSource(db);
    final track = await addTrack(db, source, locator: 'a', title: 'x' * 500);
    await addPlay(db, track, playedAt: 1);
    final result = await export(
      choices: {BackupChoice.history},
      limits: const BackupLimits(lineBytes: 400),
    );

    expect(result.dropped, 1);
    expect(result.counts['tracks'], 0);
    expect(readLines(target)['plays'], hasLength(1));
  });

  test('a number JSON cannot write drops its line only', () async {
    final source = await addSource(db);
    final bad = await addTrack(db, source, locator: 'bad');
    final good = await addTrack(db, source, locator: 'good', title: 'Good');
    await db.customStatement(
      'INSERT INTO track_details (track_id, extra_tags) VALUES (?, ?)',
      [bad, '{"v":1,"online":{"n":1e999}}'],
    );
    await db.customStatement(
      'INSERT INTO saved_items (uid, kind, source_id, remote_id, '
      'snapshot_json, saved_at, updated_at) '
      "VALUES ('s', 'album', ?, 'a', '{\"n\":1e999}', 1, 1)",
      [source],
    );
    await addPlay(db, bad, playedAt: 1);
    await addPlay(db, good, playedAt: 2);
    final result = await export();

    expect(result.dropped, 2);
    final lines = readLines(target);
    expect(lines.containsKey('saved_items'), isFalse);
    expect(lines['tracks']!.map((l) => l['title']), ['Good']);
  });

  for (final (limit, limits) in [
    (BackupLimit.fileBytes, const BackupLimits(fileBytes: 200)),
    (BackupLimit.totalBytes, const BackupLimits(totalBytes: 200)),
    (BackupLimit.entryBytes, const BackupLimits(entryBytes: 100)),
    (BackupLimit.entries, const BackupLimits(entries: 2)),
    (BackupLimit.rows, const BackupLimits(rows: 3)),
  ]) {
    test('past the ${limit.name} limit there is no file', () async {
      await _fill(db);
      await expectLater(
        export(limits: limits),
        throwsA(isA<BackupTooLarge>().having((e) => e.limit, 'limit', limit)),
      );
      expect(target.existsSync(), isFalse);
    });
  }

  // Only the finished file shows this: the manifest and the ZIP directory.
  test('a file just over its limit is deleted', () async {
    await _fill(db);
    await export();
    final size = target.lengthSync();
    target.deleteSync();

    await expectLater(
      // The random bytes of the manifest move the size by a few bytes; the
      // ZIP directory, written last, is far larger than this margin.
      export(limits: BackupLimits(fileBytes: size - 100)),
      throwsA(isA<BackupTooLarge>()),
    );
    expect(target.existsSync(), isFalse);
  });

  test('a database error leaves no file', () async {
    await _fill(db);
    await db.customStatement('DROP TABLE track_details');

    await expectLater(export(), throwsA(anything));
    expect(target.existsSync(), isFalse);
  });

  test('a file that cannot be written is a typed error', () async {
    // A file where the folder should be: the path cannot be made.
    final blocked = File('${dir.path}/blocked')..writeAsStringSync('x');
    target = File('${blocked.path}/backup.zip');

    await expectLater(export(), throwsA(isA<BackupWriteFailed>()));
  });
}
