import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/backup/data/backup_exporter.dart';
import 'package:hilody/src/backup/data/backup_file_reader.dart';
import 'package:hilody/src/backup/data/import/backup_importer.dart';
import 'package:hilody/src/backup/domain/backup_format.dart';
import 'package:hilody/src/backup/domain/backup_import.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/row_uids.dart';
import 'package:hilody/src/database/track_gc.dart';
import 'package:hilody/src/foundation/undo_break.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:logging/logging.dart';

import '../database/support/test_db.dart';
import '../support/memory_settings_store.dart';
import 'support/import_lines.dart';
import 'support/rebuild.dart';

final _plugin = sourceUidForRemote('plugin', null, 'plug');
const _dav = 'https://nas.example/dav';
const _oldDav = 'https://old.example/dav';

Row get _pluginSource => source(_plugin, 'plugin', {'root': 'plug'});
Row get _oldFolder => source('L-old', 'local', {'mount_root': '/music'});

/// Kills the reading isolate once the first batch is taken.
class _DyingReader extends BackupFileReader {
  _DyingReader(super.file, {required super.onSpawn, required this.kill});

  final void Function() kill;

  @override
  Stream<BackupBatch> batches() async* {
    await for (final batch in super.batches()) {
      yield batch;
      kill();
    }
  }
}

/// Runs [before] ahead of the first batch and [betweenPlays] after the first
/// batch of history was written; [closed] once the importer lets go.
class _WatchedReader extends BackupFileReader {
  _WatchedReader(
    super.file, {
    super.limits,
    super.onSpawn,
    this.before,
    this.betweenPlays,
  });

  final Future<void> Function()? before;
  final Future<void> Function()? betweenPlays;
  bool closed = false;

  @override
  Stream<BackupBatch> batches() async* {
    try {
      await before?.call();
      var plays = 0;
      await for (final batch in super.batches()) {
        yield batch;
        if (batch.part == BackupPart.plays && plays++ == 0) {
          await betweenPlays?.call();
        }
      }
    } finally {
      closed = true;
    }
  }
}

void main() {
  // The tests once per break, so that no break hides another: group `break 0`
  // is the control and must stay green.
  for (final number in const [
    0,
    1,
    2,
    3,
    4,
    5,
    6,
    7,
    8,
    91,
    92,
    10,
    11,
    12,
    13,
    14,
    15,
    16,
    17,
    18,
    19,
    20,
    21,
    23,
    22,
    30,
    31,
    32,
    33,
    34,
    35,
    36,
    37,
    38,
    39,
    40,
    41,
    42,
    43,
    44,
    201,
    202,
    203,
    204,
    56,
    59,
  ]) {
    group('break $number:', () {
      setUp(() => undoBreak = number);
      tearDown(() => undoBreak = 0);
      _tests();
    });
  }
}

void _tests() {
  late Directory temp;
  late AppDatabase db;
  var files = 0;

  /// A database on a file, as the app has it: its errors cross an isolate.
  AppDatabase open() => AppDatabase(
    NativeDatabase.createInBackground(
      File('${temp.path}/${files++}.db'),
      setup: configureConnection,
    ),
  );

  setUp(() {
    temp = Directory.systemTemp.createTempSync('import');
    db = open();
  });
  tearDown(() async {
    await db.close();
    temp.deleteSync(recursive: true);
  });

  File backup(Map<BackupPart, List<Row>> parts) =>
      backupOf(File('${temp.path}/${files++}.zip'), parts);

  Future<BackupImportResult> run(
    File file, {
    BackupLimits limits = const BackupLimits(),
    bool android = false,
    bool revive = true,
    LibraryReadRules? rules,
    BackupFileReader? reader,
  }) => importBackup(
    db,
    reader ?? BackupFileReader(file, limits: limits),
    readRules: rules ?? LibraryReadRules.defaults,
    grouping: AlbumGrouping.defaults,
    androidStorage: android,
    revive: revive,
  );

  Future<List<Row>> all(String sql, [AppDatabase? of]) async => [
    for (final row in await (of ?? db).customSelect(sql).get()) row.data,
  ];

  Future<Object?> one(String sql) async =>
      (await all(sql)).single.values.single;

  /// A music folder of this device.
  Future<int> folder(
    String uid,
    String root, {
    bool scanned = true,
    AppDatabase? of,
  }) async {
    final into = of ?? db;
    final id = await addSource(into, uid: uid);
    await addMount(into, id, root: root);
    if (scanned) {
      await into.customStatement(
        'UPDATE source_mounts SET last_scan_at = 1 WHERE source_id = ?',
        [id],
      );
    }
    return id;
  }

  Future<int> track(
    int sourceId,
    String locator, [
    Row more = const {},
    AppDatabase? of,
  ]) => insertRow(of ?? db, 'tracks', {
    'uid': 'here-$sourceId-$locator',
    'source_id': sourceId,
    'locator': locator,
    'rel_path': locator,
    'title': locator,
    'added_at': 1,
    'updated_at': 1,
    ...more,
  });

  /// Everything an import may write.
  Future<Map<String, List<Row>>> snapshot() async => {
    for (final table in const [
      'sources',
      'source_mounts',
      'tracks',
      'track_details',
      'track_artists',
      'track_album_artists',
      'playlists',
      'playlist_entries',
      'saved_items',
      'saved_item_tracks',
      'play_log',
    ])
      table: await all('SELECT * FROM $table ORDER BY rowid'),
  };

  Map<BackupPart, List<Row>> everyPart() => {
    BackupPart.sources: [_pluginSource],
    BackupPart.tracks: [
      song('t1', _plugin, 'one', {
        'comment': 'c',
        'artists': ['Ann'],
        'status': 'remote',
      }),
    ],
    BackupPart.libraryTracks: [inLibrary('t1', 100)],
    BackupPart.playlists: [playlist('p1')],
    BackupPart.playlistEntries: [entry('e1', 'p1', 't1')],
    BackupPart.savedItems: [saved('s1', _plugin, 'al')],
    BackupPart.savedItemTracks: [savedSong('s1', 't1')],
    BackupPart.plays: [play('h1', 't1'), play('h2', 't1')],
  };

  group('a round trip', () {
    /// The names of the songs the plan of the file format calls hard: a
    /// compilation without a list of album artists, a list without its text,
    /// and a text that is not the joined list.
    Future<void> names(
      AppDatabase of,
      int sourceId,
      String from,
      String prefix,
      Row more,
    ) async {
      final samples = <(String, Row, Map<String, List<String>>)>[
        (
          'va',
          {'album': '$prefix Hits', 'album_artist': 'Various Artists'},
          {
            'track_artists': ['Ann'],
          },
        ),
        (
          'list',
          {'album': '$prefix Solo', 'artist': 'Zed'},
          {
            'track_artists': ['Zed'],
            'track_album_artists': ['Zed'],
          },
        ),
        (
          'and',
          {'artist': 'A & B'},
          {
            'track_artists': ['A', 'B'],
          },
        ),
      ];
      for (final (name, columns, lists) in samples) {
        final id = await track(sourceId, '$prefix-$name', {
          'uid': trackUid(from, '$prefix-$name'),
          ...columns,
          ...more,
        }, of);
        for (final MapEntry(key: table, value: values) in lists.entries) {
          for (final (position, value) in values.indexed) {
            await insertRow(of, table, {
              'track_id': id,
              'artist_key': groupKey(value),
              'artist_name': value,
              'position': position,
            });
          }
        }
      }
    }

    test('brings back every column it took', () async {
      final old = open();
      addTearDown(old.close);
      final local = await folder('L-old', '/music', of: old);
      final plugin = await addSource(
        old,
        uid: _plugin,
        kind: 'plugin',
        root: 'plug',
      );
      Future<int> cloud(String uid, String account, String root, int? gone) =>
          insertRow(old, 'sources', {
            'uid': uid,
            'kind': 'webdav',
            'name': uid,
            'account': account,
            'root': root,
            'added_at': 1,
            'updated_at': 1,
            'deleted_at': ?gone,
          });
      final live = await cloud('W-old', 'me', _dav, null);
      final goneUid = sourceUidForRemote('webdav', 'gone', _oldDav);
      final gone = await cloud(goneUid, 'gone', _oldDav, 5000);
      final card = await addSource(old, uid: 'X-old');
      await addMount(old, card, root: '/sd', enabled: false);
      await old.customStatement(
        'UPDATE sources SET deleted_at = 5000 WHERE id = ?',
        [card],
      );

      const hidden = {'status': 'hidden', 'missing_since': 4400};
      String uidIn(String from, String locator) => trackUid(from, locator);
      final matched = await track(local, 'a/one.flac', {
        'uid': uidIn('L-old', 'a/one.flac'),
      }, old);
      final lost = await track(local, 'lost.flac', {
        'uid': uidIn('L-old', 'lost.flac'),
        'status': 'missing',
        'missing_since': 4500,
      }, old);
      final excluded = await track(local, 'ring/tone.mp3', {
        'uid': uidIn('L-old', 'ring/tone.mp3'),
        ...hidden,
      }, old);
      final full = await track(plugin, 'full', {
        'uid': uidIn(_plugin, 'full'),
        'status': 'remote',
        'in_library': 1,
        'size_bytes': 123,
        'duration_ms': 200000,
        'title': 'One',
        'artist': 'Ann',
        'album': 'Alb',
        'album_artist': 'Ann',
        'genre': 'Pop',
        'composer': 'Cee',
        'language': 'vi',
        'track_no': 2,
        'disc_no': 1,
        'year': 2001,
        'cover_url': 'https://img.example.com/c.jpg',
        'web_url': 'https://example.com/one',
        'title_sort': 'one sorted',
        'artist_sort': 'ann sorted',
        'album_sort': 'alb sorted',
        'language_detected': 1,
        'track_total': 12,
        'disc_total': 2,
        'compilation': 0,
        'release_type': 'album',
        'mb_album_id': 'mb-1',
        'bitrate': 900,
        'sample_rate': 44100,
        'bit_depth': 16,
        'channels': 2,
        'codec': 'FLAC',
        'added_at': 6000,
      }, old);
      await insertRow(old, 'track_details', {
        'track_id': full,
        'comment': 'A note',
        'extra_tags':
            '{"v":1,"releaseDate":"2001-02-03","description":"About",'
            '"rgTrackGain":-6.5,"rgTrackKind":"rg","rgTrackPeak":0.9,'
            '"online":{"artist":"a-1"}}',
      });
      for (final (table, key, name, values) in const [
        ('track_artists', 'artist_key', 'artist_name', ['Ann']),
        ('track_album_artists', 'artist_key', 'artist_name', ['Ann']),
        ('track_composers', 'composer_key', 'composer_name', ['Cee']),
        ('track_genres', 'genre_key', 'genre_name', ['Pop', 'Rock']),
      ]) {
        for (final (position, value) in values.indexed) {
          await insertRow(old, table, {
            'track_id': full,
            key: groupKey(value),
            name: value,
            'position': position,
          });
        }
      }
      await names(old, plugin, _plugin, 'plug', {'status': 'remote'});
      await names(old, gone, goneUid, 'gone', {'status': 'remote'});
      final cloudSong = await track(live, 'w.mp3', {
        'uid': uidIn('W-old', 'w.mp3'),
        'status': 'remote',
      }, old);
      final cardSong = await track(card, 'x.mp3', {
        'uid': uidIn('X-old', 'x.mp3'),
        ...hidden,
      }, old);

      await insertRow(old, 'playlists', {
        'uid': 'pl-1',
        'name': 'Road',
        'name_key': 'road',
        'description': 'For the road',
        'origin_source_id': local,
        'origin_locator': 'road.m3u',
        'origin_revision': 'r1',
        'created_at': 100,
        'updated_at': 200,
      });
      final list =
          (await all('SELECT id FROM playlists', old)).single['id']! as int;
      final favorites = await insertRow(old, 'playlists', {
        'uid': favoritesPlaylistUid,
        'name': 'Favorites',
        'kind': 'favorites',
        'description': '',
        'created_at': 110,
        'updated_at': 210,
      });
      final ids = [
        for (final row in await all('SELECT id FROM tracks ORDER BY id', old))
          row['id']! as int,
      ];
      for (final (i, id) in ids.indexed) {
        await addEntry(
          old,
          list,
          id,
          // One letter each: a key never ends in a zero.
          sortKey: 'a${String.fromCharCode(0x61 + i)}',
          uid: 'pe-$i',
          now: 1000 + i,
        );
      }
      await addEntry(
        old,
        favorites,
        matched,
        sortKey: 'a0',
        uid: favoriteEntryUid(
          favoritesPlaylistUid,
          uidIn('L-old', 'a/one.flac'),
        ),
      );
      final item = await insertRow(old, 'saved_items', {
        'uid': savedItemUid(_plugin, 'album', 'alb-9'),
        'kind': 'album',
        'source_id': plugin,
        'remote_id': 'alb-9',
        'snapshot_json': '{"title":"An album"}',
        'saved_at': 300,
        'updated_at': 301,
      });
      await insertRow(old, 'saved_item_tracks', {
        'saved_item_id': item,
        'track_id': full,
        'position': 1,
        'kept': 1,
        'added_at': 302,
        'deleted_at': 303,
      });
      for (final (i, id) in [lost, excluded, cloudSong, cardSong].indexed) {
        await insertRow(old, 'play_log', {
          'uid': 'h$i',
          'track_id': id,
          'played_at': 700 + i,
          'listened_ms': 30000,
          'device_id': 'phone',
          'context_kind': i == 0 ? 'folder' : 'playlist',
          'context_ref': i == 0 ? 'L-old:a' : 'pl-1',
          'skipped': i == 1 ? 1 : 0,
          'updated_at': 1,
        });
      }

      final target = File('${temp.path}/trip.zip');
      await exportBackup(
        old,
        target,
        choices: BackupChoice.values.toSet(),
        appVersion: '1',
        customCovers: temp,
        settings: MemorySettingsStore(),
        now: DateTime.fromMillisecondsSinceEpoch(20000),
      );

      // The new device: the same folder and account under other uids, its
      // files scanned.
      final here = await folder('L-new', '/music');
      await track(here, 'a/one.flac', {'uid': uidIn('L-new', 'a/one.flac')});
      await insertRow(db, 'excluded_folders', {
        'uid': 'exc',
        'source_id': here,
        'folder_key': 'ring',
        'display_path': 'ring',
        'added_at': 1,
        'updated_at': 1,
      });
      await insertRow(db, 'sources', {
        'uid': 'W-new',
        'kind': 'webdav',
        'name': 'W-old',
        'account': 'me',
        'root': _dav,
        'added_at': 1,
        'updated_at': 1,
      });

      final result = await run(target);
      expect(result.status, BackupImportStatus.done);
      expect((result.unmatched, result.invalid), (0, 0));

      // What may differ: the uids of the two sources this device already had,
      // and what is made from them.
      final renamed = <String, String>{
        'L-new': 'L-old',
        'W-new': 'W-old',
        for (final path in ['a/one.flac', 'lost.flac', 'ring/tone.mp3'])
          uidIn('L-new', path): uidIn('L-old', path),
        favoriteEntryUid(
          favoritesPlaylistUid,
          uidIn('L-new', 'a/one.flac'),
        ): favoriteEntryUid(
          favoritesPlaylistUid,
          uidIn('L-old', 'a/one.flac'),
        ),
        uidIn('W-new', 'w.mp3'): uidIn('W-old', 'w.mp3'),
      };
      String asBefore(String value) => renamed[value] ?? value;
      final before = await dump(old);
      final after = await dump(db);
      for (final part in const [
        'sources',
        'tracks',
        'library_tracks',
        'playlists',
        'playlist_entries',
        'saved_items',
        'saved_item_tracks',
        'plays',
      ]) {
        final got = {
          for (final MapEntry(:key, :value) in after[part]!.entries)
            key.split(' ').map(asBefore).join(' '): {
              for (final MapEntry(key: column, value: v) in value.entries)
                column: v is String ? asBefore(v) : v,
            },
        };
        final want = before[part]!;
        // The file of this device keeps its own row.
        got.remove(uidIn('L-old', 'a/one.flac'));
        want.remove(uidIn('L-old', 'a/one.flac'));
        // The app fills in an empty sort title.
        for (final key in want.keys) {
          if (want[key]!['title_sort'] != '') continue;
          expect(got[key]?['title_sort'], isNotEmpty);
          want[key]!['title_sort'] = got[key]?['title_sort'];
        }
        // A folder of the old device means nothing here.
        if (part == 'plays') want['h0']!['context_ref'] = null;
        // Every difference at once, not the first one only.
        expect([
          for (final key in {...want.keys, ...got.keys})
            for (final column in {...?want[key]?.keys, ...?got[key]?.keys})
              if (!equals(want[key]?[column]).matches(got[key]?[column], {}))
                '$part $key $column: '
                    '${got[key]?[column]} instead of ${want[key]?[column]}',
        ], isEmpty);
      }
    });
  });

  test('the summary counts the playlists of the user', () async {
    final file = backup({
      BackupPart.playlists: [
        // Empty Favorites are still not a playlist of the user.
        playlist(favoritesPlaylistUid, {'kind': 'favorites'}),
        playlist('p1'),
        playlist('q', {'kind': 'queue'}),
      ],
    });

    final summary = await BackupFileReader(file).inspect();
    expect((summary.userPlaylists, summary.favorites), (1, 0));
  });

  test('a second import writes nothing', () async {
    final file = backup(everyPart());
    expect((await run(file)).status, BackupImportStatus.done);
    final first = await snapshot();

    final again = await run(file);
    expect(again.status, BackupImportStatus.nothingNew);
    expect(again.counts.total, 0);
    expect(await snapshot(), first);
  });

  for (final (name, event) in const [
    ('sources', 'INSERT ON sources'),
    ('songs', 'INSERT ON tracks'),
    ('details', 'INSERT ON track_details'),
    ('names', 'INSERT ON track_artists'),
    ('the Library', 'UPDATE OF in_library ON tracks'),
    ('playlists', 'INSERT ON playlists'),
    ('entries', 'INSERT ON playlist_entries'),
    ('saved items', 'INSERT ON saved_items'),
    ('saved songs', 'INSERT ON saved_item_tracks'),
  ]) {
    test('a failure writing $name changes nothing', () async {
      await db.customStatement(
        'CREATE TRIGGER boom BEFORE $event '
        "BEGIN SELECT RAISE(ABORT, 'boom'); END",
      );
      final before = await snapshot();

      final result = await run(backup(everyPart()));
      expect(result.status, BackupImportStatus.failed);
      expect(result.counts.total, 0);
      expect(await snapshot(), before);
    });
  }

  test('history that fails half way is partial, then finished', () async {
    await db.customStatement(
      'CREATE TRIGGER boom BEFORE INSERT ON play_log '
      "WHEN new.uid = 'h2' BEGIN SELECT RAISE(ABORT, 'boom'); END",
    );
    final file = backup(everyPart());
    const small = BackupLimits(batchRows: 1);

    final first = await run(file, limits: small);
    expect(first.status, BackupImportStatus.partial);
    expect(first.counts.plays, 1);
    expect(first.counts.songs, 1);

    await db.customStatement('DROP TRIGGER boom');
    final second = await run(file, limits: small);
    expect(second.status, BackupImportStatus.done);
    expect(second.counts.plays, 1);
    expect(await one('SELECT count(*) FROM play_log'), 2);
    expect(await one('SELECT play_count FROM play_stats'), 2);
    expect(await one('SELECT device_id FROM play_log LIMIT 1'), 'backup');
  });

  test('a lost song cleaned up before its plays is partial', () async {
    await folder('L-new', '/music');
    const lost = {'status': 'missing', 'missing_since': 5};
    final file = backup({
      BackupPart.sources: [_oldFolder],
      BackupPart.tracks: [
        song('t1', 'L-old', 'a.mp3', lost),
        song('t2', 'L-old', 'b.mp3', lost),
      ],
      BackupPart.plays: [play('h1', 't1'), play('h2', 't2')],
    });
    const small = BackupLimits(batchRows: 1);

    final first = await run(
      file,
      reader: _WatchedReader(
        file,
        limits: small,
        betweenPlays: () =>
            collectOrphanTracks(db, now: DateTime.now().millisecondsSinceEpoch),
      ),
    );
    expect(first.status, BackupImportStatus.partial);
    expect((first.counts.plays, first.unmatched), (1, 1));

    final second = await run(file, limits: small);
    expect(second.status, BackupImportStatus.done);
    expect((second.counts.songs, second.counts.plays), (1, 1));
    expect(await one('SELECT count(*) FROM play_log'), 2);
  });

  /// A lost folder of the old device, its song in a playlist.
  File moved(Row more) => backup({
    BackupPart.sources: [
      source('L-old', 'local', {'mount_root': '/old'}),
    ],
    BackupPart.tracks: [song('t1', 'L-old', 'x/y/song.mp3', more)],
    BackupPart.playlists: [playlist('p1')],
    BackupPart.playlistEntries: [entry('e1', 'p1', 't1')],
  });

  Future<List<Row>> entries() => all(
    'SELECT t.locator FROM playlist_entries AS e '
    'JOIN tracks AS t ON t.id = e.track_id ORDER BY e.uid',
  );

  test('a song lost in a folder turned off here is created hidden', () async {
    await folder('L-new', '/music');
    await db.customStatement('UPDATE source_mounts SET enabled = 0');

    await run(
      backup({
        BackupPart.sources: [_oldFolder],
        BackupPart.tracks: [
          song('t1', 'L-old', 'a.mp3', {
            'status': 'missing',
            'missing_since': 5,
          }),
        ],
      }),
    );
    expect(await all('SELECT status FROM tracks'), [
      {'status': 'hidden'},
    ]);
  });

  test('a file elsewhere is taken by the folders it has in common', () async {
    final here = await folder('L-new', '/music');
    await track(here, 'a/y/song.mp3', {'size_bytes': 5});
    await track(here, 'b/x/y/song.mp3', {'size_bytes': 5});

    await run(moved({'size_bytes': 5}));
    expect(await entries(), [
      {'locator': 'b/x/y/song.mp3'},
    ]);
  });

  test('two files that fit equally well are none', () async {
    final here = await folder('L-new', '/music');
    await track(here, 'a/y/song.mp3', {'size_bytes': 5});
    await track(here, 'b/y/song.mp3', {'size_bytes': 5});

    final result = await run(moved({'size_bytes': 5}));
    expect(await entries(), isEmpty);
    expect(result.unmatched, 1);
  });

  test('a half scanned library is not searched by name', () async {
    final first = await folder('one', '/one');
    await folder('two', '/two', scanned: false);
    await track(first, 'copy/song.mp3', {'size_bytes': 5});

    final result = await run(moved({'size_bytes': 5}));
    expect(await entries(), isEmpty);
    expect(result.unmatched, 1);
  });

  for (final status in const ['missing', 'hidden']) {
    test('a $status song here is never found by name or tags', () async {
      final here = await folder('L-new', '/music');
      const tags = {'title': 'Same', 'artist': 'Ann', 'duration_ms': 3000};
      await track(here, 'b/song.mp3', {
        'size_bytes': 5,
        'status': status,
        'missing_since': 5,
      });
      await track(here, 'b/other.mp3', {
        ...tags,
        'status': status,
        'missing_since': 5,
      });

      final result = await run(
        backup({
          BackupPart.sources: [_oldFolder],
          BackupPart.tracks: [
            song('t1', 'L-old', 'a/song.mp3', {'size_bytes': 5}),
            song('t2', 'L-old', 'a/renamed.mp3', tags),
          ],
          BackupPart.playlists: [playlist('p1')],
          BackupPart.playlistEntries: [
            entry('e1', 'p1', 't1'),
            entry('e2', 'p1', 't2'),
          ],
        }),
      );
      expect(await entries(), isEmpty);
      expect(result.unmatched, 2);
    });
  }

  test('a lost song is not created before the search by name', () async {
    await folder('L-new', '/music');
    await folder('two', '/two', scanned: false);

    await run(
      backup({
        BackupPart.sources: [_oldFolder],
        BackupPart.tracks: [
          song('t1', 'L-old', 'a.mp3', {
            'status': 'missing',
            'missing_since': 5,
          }),
        ],
      }),
    );
    expect(await all('SELECT * FROM tracks'), isEmpty);
  });

  test('songs the old device had lost are created as lost', () async {
    final here = await folder('L-new', '/music');
    await insertRow(db, 'excluded_folders', {
      'uid': 'exc',
      'source_id': here,
      'folder_key': 'ring',
      'display_path': 'ring',
      'added_at': 1,
      'updated_at': 1,
    });
    await run(
      backup({
        BackupPart.sources: [_oldFolder],
        BackupPart.tracks: [
          song('t1', 'L-old', 'gone.mp3', {
            'status': 'missing',
            'missing_since': 5,
          }),
          song('t2', 'L-old', 'ring/a.mp3', {'status': 'hidden'}),
          song('t3', 'L-old', 'waits.mp3'),
        ],
      }),
    );
    expect(await all('SELECT locator, status FROM tracks ORDER BY locator'), [
      {'locator': 'gone.mp3', 'status': 'missing'},
      {'locator': 'ring/a.mp3', 'status': 'hidden'},
    ]);
  });

  test('a removed folder and account come back removed', () async {
    final account = sourceUidForRemote('webdav', 'gone', _oldDav);
    final file = backup({
      BackupPart.sources: [
        source('X-old', 'local', {'mount_root': '/sd', 'deleted_at': 9}),
        source(account, 'webdav', {
          'account': 'gone',
          'root': _oldDav,
          'deleted_at': 9,
        }),
      ],
      BackupPart.tracks: [
        song('t1', 'X-old', 'a.mp3', {'status': 'hidden'}),
        song('t2', account, 'b.mp3', {'status': 'remote'}),
      ],
      BackupPart.playlists: [
        playlist(favoritesPlaylistUid, {'kind': 'favorites'}),
      ],
      BackupPart.playlistEntries: [
        entry('e1', favoritesPlaylistUid, 't1'),
        entry('e2', favoritesPlaylistUid, 't2'),
      ],
      BackupPart.plays: [play('h1', 't1'), play('h2', 't2')],
    });
    await run(file);
    expect(await one('SELECT count(*) FROM play_log'), 2);
    expect(await one('SELECT count(*) FROM playlist_entries'), 2);
    expect(
      await one('SELECT count(*) FROM sources WHERE deleted_at IS NULL'),
      0,
    );
    expect(await all('SELECT enabled, root FROM source_mounts'), [
      {'enabled': 0, 'root': '/sd'},
      {'enabled': 0, 'root': null},
    ]);
    expect(await one('SELECT count(credential_ref) FROM sources'), 0);

    // The songs are found in their removed sources, not created again.
    final again = await run(file);
    expect(again.status, BackupImportStatus.nothingNew);
  });

  test('a song of a removed music folder waits for the scan', () async {
    final here = await folder('L-new', '/music', scanned: false);
    final file = backup({
      BackupPart.sources: [
        source('X-old', 'local', {'mount_root': '/music/sub', 'deleted_at': 9}),
      ],
      BackupPart.tracks: [
        song('t1', 'X-old', 'a.mp3', {'status': 'hidden', 'size_bytes': 5}),
      ],
      BackupPart.playlists: [playlist('p1')],
      BackupPart.playlistEntries: [entry('e1', 'p1', 't1')],
    });

    await run(file);
    expect(await all('SELECT * FROM tracks'), isEmpty);

    await track(here, 'sub/a.mp3', {'size_bytes': 5});
    await db.customStatement('UPDATE source_mounts SET last_scan_at = 1');
    await run(file);
    expect(await entries(), [
      {'locator': 'sub/a.mp3'},
    ]);
  });

  test('a plugin song never becomes a file of the same name', () async {
    final here = await folder('L-new', '/music');
    const same = {
      'title': 'Same',
      'artist': 'Ann',
      'album': 'Alb',
      'duration_ms': 1000,
    };
    await track(here, 'same.mp3', same);

    await run(
      backup({
        BackupPart.sources: [_pluginSource],
        BackupPart.tracks: [song('t1', _plugin, 'id-1', same)],
      }),
    );
    expect(await one('SELECT count(*) FROM tracks'), 2);
    expect(
      await one("SELECT status FROM tracks WHERE locator = 'id-1'"),
      'remote',
    );
  });

  test('a file is found by its tags, never by edited ones', () async {
    final here = await folder('L-new', '/music');
    const tags = {'artist': 'Ann', 'album': 'Alb', 'duration_ms': 3000};
    await track(here, 'renamed.mp3', {'title': 'Same', ...tags});
    File of(Row more) =>
        moved({'title': 'Same', ...tags, 'duration_ms': 4000, ...more});

    await run(of({'edited': true}));
    expect(await entries(), isEmpty);

    await run(of(const {}));
    expect(await entries(), [
      {'locator': 'renamed.mp3'},
    ]);
  });

  test('songs without an artist are not the same by their title', () async {
    final here = await folder('L-new', '/music');
    await track(here, 'B/Track 01.mp3', {
      'title': 'Track 01.mp3',
      'duration_ms': 201000,
      'size_bytes': 6,
    });

    final result = await run(
      moved({'title': 'Track 01.mp3', 'duration_ms': 200000, 'size_bytes': 5}),
    );
    expect(await entries(), isEmpty);
    expect(result.unmatched, 1);
  });

  test('Android paths match without letter case', () async {
    final here = await folder('L-new', '/music');
    await track(here, 'Music/A.mp3');
    final file = backup({
      BackupPart.sources: [_oldFolder],
      BackupPart.tracks: [song('t1', 'L-old', 'music/a.mp3')],
      BackupPart.playlists: [playlist('p1')],
      BackupPart.playlistEntries: [entry('e1', 'p1', 't1')],
    });
    await run(file);
    expect(await entries(), isEmpty);
    await run(file, android: true);
    expect(await entries(), hasLength(1));
  });

  final splitting = LibraryReadRules(separators: const [',', '/', ';']);

  test('names of a plugin are not split again', () async {
    await run(
      rules: splitting,
      backup({
        BackupPart.sources: [_pluginSource],
        BackupPart.tracks: [
          song('t1', _plugin, 'one', {
            'artists': ['Ann, Bo', 'AC/DC', 'Him/Her'],
          }),
        ],
      }),
    );
    expect(
      await all('SELECT artist_name FROM track_artists ORDER BY position'),
      [
        {'artist_name': 'Ann, Bo'},
        {'artist_name': 'AC/DC'},
        {'artist_name': 'Him/Her'},
      ],
    );
  });

  test('tag values marked raw are split as this device reads them', () async {
    await run(
      rules: splitting,
      backup({
        BackupPart.sources: [
          source('X-old', 'local', {'deleted_at': 9}),
        ],
        BackupPart.tracks: [
          song('t1', 'X-old', 'a.mp3', {
            'artists': ['Ann; Bo'],
            'raw_names': true,
          }),
        ],
      }),
    );
    expect(
      await all('SELECT artist_name FROM track_artists ORDER BY position'),
      [
        {'artist_name': 'Ann'},
        {'artist_name': 'Bo'},
      ],
    );
  });

  test('a compilation stays one album', () async {
    await run(
      backup({
        BackupPart.sources: [_pluginSource],
        BackupPart.tracks: [
          // A text without a list of album artists.
          for (final artist in ['Ann', 'Bo'])
            song('v$artist', _plugin, 'v$artist', {
              'album': 'Hits',
              'album_artist': 'Various Artists',
              'artists': [artist],
            }),
          // A list the app derived itself, without the text.
          for (final artist in ['Ann', 'Bo'])
            song('c$artist', _plugin, 'c$artist', {
              'album': 'Mix',
              'compilation': 1,
              'artists': [artist],
              'album_artists': [artist],
            }),
        ],
      }),
    );
    expect(
      await all(
        'SELECT album, count(DISTINCT album_artist_key) AS n FROM tracks '
        'GROUP BY album ORDER BY album',
      ),
      [
        {'album': 'Hits', 'n': 1},
        {'album': 'Mix', 'n': 1},
      ],
    );
  });

  test('a moved cloud song keeps its uid from the new one', () async {
    final account = await insertRow(db, 'sources', {
      'uid': 'W',
      'kind': 'webdav',
      'name': 'W',
      'account': 'me',
      'root': _dav,
      'added_at': 1,
      'updated_at': 1,
    });
    // Once at `a.mp3`, now moved: it still holds that uid.
    await track(account, 'b.mp3', {
      'uid': trackUid('W', 'a.mp3'),
      'status': 'remote',
    });

    final result = await run(
      backup({
        BackupPart.sources: [source('W', 'webdav')],
        BackupPart.tracks: [
          song('t1', 'W', 'a.mp3', {'status': 'remote'}),
        ],
      }),
    );
    expect(result.status, BackupImportStatus.done);
    expect(await one('SELECT count(DISTINCT uid) FROM tracks'), 2);
  });

  test('only a safe https link of a plugin song is kept', () async {
    const links = {
      'a': 'http://img.example.com/a.jpg',
      'b': 'https://192.168.1.2/b.jpg',
      'c': 'https://img.example.com/c.jpg?token=x',
      'd': 'https://img.example.com/d.jpg',
    };
    await run(
      backup({
        BackupPart.sources: [_pluginSource],
        BackupPart.tracks: [
          for (final MapEntry(:key, :value) in links.entries)
            song(key, _plugin, key, {'cover_url': value}),
        ],
      }),
    );
    expect(await all('SELECT cover_url FROM tracks ORDER BY locator'), [
      {'cover_url': null},
      {'cover_url': null},
      {'cover_url': null},
      {'cover_url': links['d']},
    ]);
  });

  test('the Library keeps its date over a later playlist entry', () async {
    final plugin = await addSource(
      db,
      uid: _plugin,
      kind: 'plugin',
      root: 'plug',
    );
    await track(plugin, 'one', {'status': 'remote'});

    await run(backup(everyPart()));
    expect(await one("SELECT added_at FROM tracks WHERE locator = 'one'"), 100);
  });

  test('a favourite already here is not added twice', () async {
    final here = await folder('L-new', '/music');
    final id = await track(here, 'a.mp3');
    final favorites = await addPlaylist(
      db,
      uid: favoritesPlaylistUid,
      kind: 'favorites',
    );
    await addEntry(
      db,
      favorites,
      id,
      sortKey: 'a0',
      uid: favoriteEntryUid(favoritesPlaylistUid, 'here-$here-a.mp3'),
    );

    await run(
      backup({
        BackupPart.sources: [_oldFolder],
        BackupPart.tracks: [song('t1', 'L-old', 'a.mp3')],
        BackupPart.playlists: [
          playlist(favoritesPlaylistUid, {'kind': 'favorites'}),
        ],
        BackupPart.playlistEntries: [
          entry(
            favoriteEntryUid(favoritesPlaylistUid, 't1'),
            favoritesPlaylistUid,
            't1',
          ),
        ],
      }),
    );
    expect(await one('SELECT count(*) FROM playlist_entries'), 1);
  });

  test('an entry uid of another list is a bad line', () async {
    final here = await folder('L-new', '/music');
    final id = await track(here, 'a.mp3');
    final other = await addPlaylist(db, uid: 'other');
    await addEntry(db, other, id, sortKey: 'a0', uid: 'e1');
    await db.customStatement('UPDATE playlist_entries SET deleted_at = 5');

    final result = await run(
      backup({
        BackupPart.sources: [_oldFolder],
        BackupPart.tracks: [
          song('t1', 'L-old', 'a.mp3'),
          song('t2', 'L-old', 'not-here.mp3'),
        ],
        BackupPart.playlists: [
          playlist('p1'),
          playlist('q', {'kind': 'queue'}),
        ],
        BackupPart.playlistEntries: [
          entry('e1', 'p1', 't1'),
          // Of the refused list.
          entry('e2', 'q', 't1'),
          // Its song is not here: counted as that, once.
          entry('e1', 'p1', 't2'),
        ],
      }),
    );
    expect((result.invalid, result.unmatched), (3, 1));
    expect(await one('SELECT deleted_at FROM playlist_entries'), 5);
    expect(await one("SELECT count(*) FROM playlists WHERE uid = 'q'"), 0);
  });

  test('what was removed comes back when asked for', () async {
    final file = backup(everyPart());
    await run(file);
    await db.customStatement('UPDATE playlist_entries SET deleted_at = 5');
    await db.customStatement('UPDATE saved_items SET deleted_at = 5');

    final result = await run(file);
    expect(result.counts.playlistEntries, 1);
    expect(result.counts.savedItems, 1);
    expect(
      await one('SELECT count(*) FROM playlist_entries WHERE deleted_at = 5'),
      0,
    );
    expect(await one('SELECT deleted_at FROM saved_items'), null);
  });

  test('favourites added or brought back are counted apart', () async {
    final file = backup({
      ...everyPart(),
      BackupPart.playlists: [
        playlist('p1'),
        playlist(favoritesPlaylistUid, {'kind': 'favorites'}),
      ],
      BackupPart.playlistEntries: [
        entry('e1', 'p1', 't1'),
        entry('e2', favoritesPlaylistUid, 't1'),
      ],
    });
    final first = (await run(file)).counts;
    expect((first.playlistEntries, first.favorites), (2, 1));
    // Favorites is new to the device and is not one of the user's playlists.
    expect(first.playlists, 1);

    await db.customStatement('UPDATE playlist_entries SET deleted_at = 5');
    final again = (await run(file)).counts;
    expect((again.playlistEntries, again.favorites), (2, 1));
  });

  test('what was removed stays removed when not asked for', () async {
    final file = backup(everyPart());
    await run(file);
    await db.customStatement('UPDATE playlist_entries SET deleted_at = 5');
    await db.customStatement('UPDATE saved_items SET deleted_at = 5');

    final result = await run(file, revive: false);
    expect(result.counts.total, 0);
    expect(await one('SELECT deleted_at FROM playlist_entries'), 5);
    expect(await one('SELECT deleted_at FROM saved_items'), 5);
  });

  test('a file cannot install a plugin or claim another one', () async {
    final result = await run(
      backup({
        BackupPart.sources: [
          source('src-forged', 'plugin', {'root': 'plug'}),
          _pluginSource,
        ],
        BackupPart.tracks: [song('t1', 'src-forged', 'one')],
      }),
    );
    expect(result.invalid, 1);
    expect(await all('SELECT uid FROM sources'), [
      {'uid': _plugin},
    ]);
    expect(await all('SELECT * FROM tracks'), isEmpty);
    expect(await all('SELECT * FROM plugins'), isEmpty);
  });

  test('a context that names an old source is left empty', () async {
    final va = encodeKey('$vaAlbumArtistPrefix$_plugin/0a1b2c3d\u0000hits');
    await run(
      backup({
        ...everyPart(),
        BackupPart.plays: [
          play('h1', 't1', {
            'context_kind': 'folder',
            'context_ref': '$_plugin:a',
          }),
          play('h2', 't1', {'context_kind': 'album', 'context_ref': va}),
          play('h3', 't1', {'context_kind': 'playlist', 'context_ref': 'p1'}),
        ],
      }),
    );
    expect(
      await all('SELECT context_kind, context_ref FROM play_log ORDER BY uid'),
      [
        {'context_kind': 'folder', 'context_ref': null},
        {'context_kind': 'album', 'context_ref': null},
        {'context_kind': 'playlist', 'context_ref': 'p1'},
      ],
    );
  });

  test('the file is opened before the library is locked', () async {
    final reading = Completer<void>();
    final gate = Completer<void>();
    final file = backup(everyPart());
    final running = run(
      file,
      reader: _WatchedReader(
        file,
        before: () {
          reading.complete();
          return gate.future;
        },
      ),
    );
    await reading.future;

    try {
      await db
          .customSelect('SELECT 1')
          .get()
          .timeout(const Duration(seconds: 5));
    } finally {
      gate.complete();
    }
    expect((await running).status, BackupImportStatus.done);
  });

  test('the reader is closed when writing fails', () async {
    await db.customStatement(
      'CREATE TRIGGER boom BEFORE INSERT ON tracks '
      "BEGIN SELECT RAISE(ABORT, 'boom'); END",
    );
    final file = backup(everyPart());
    final exit = ReceivePort();
    addTearDown(exit.close);
    final reader = _WatchedReader(
      file,
      onSpawn: (isolate) => isolate.addOnExitListener(exit.sendPort),
    );

    final result = await run(file, reader: reader);
    expect(result.status, BackupImportStatus.failed);
    expect(reader.closed, isTrue);
    // The reading isolate waits for ever unless it is ended.
    await exit.first.timeout(const Duration(seconds: 20));
  });

  test('a reader that dies leaves the database as it was and usable', () async {
    final file = backup(everyPart());
    Isolate? isolate;
    final before = await snapshot();

    final result =
        await run(
          file,
          reader: _DyingReader(
            file,
            onSpawn: (spawned) => isolate = spawned,
            kill: () => isolate?.kill(priority: Isolate.immediate),
          ),
        ).timeout(
          const Duration(seconds: 20),
          onTimeout: () {
            // The old one is held by the hung transaction: leave it.
            db = open();
            fail('the import hung on a dead reader');
          },
        );
    expect(result.status, BackupImportStatus.failed);
    expect(result.error, isA<BackupUnreadable>());
    expect(await snapshot(), before);
  });

  test('the log never quotes the file', () async {
    final records = <String>[];
    final level = Logger.root.level;
    Logger.root.level = Level.ALL;
    final listening = Logger.root.onRecord.listen(
      (r) => records.add('${r.message} ${r.error} ${r.stackTrace}'),
    );
    addTearDown(() {
      Logger.root.level = level;
      return listening.cancel();
    });
    // A statement that binds the name itself: its error quotes it.
    await db.customStatement(
      'CREATE TRIGGER boom BEFORE INSERT ON playlists '
      "BEGIN SELECT RAISE(ABORT, 'boom'); END",
    );

    await run(
      backup({
        BackupPart.playlists: [
          playlist('p1', {'name': 'PRIVATE-NAME'}),
        ],
      }),
    );
    expect(records.join(), contains('import failed'));
    expect(records.join(), isNot(contains('PRIVATE-NAME')));
  });
}
