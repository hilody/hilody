import 'dart:io';

import 'package:hilody/src/foundation/undo_break.dart';
import 'package:drift/drift.dart'
    show ApplyInterceptor, QueryExecutor, QueryInterceptor;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/backup/data/backup_exporter.dart';
import 'package:hilody/src/backup/data/backup_file_reader.dart';
import 'package:hilody/src/backup/data/import/backup_importer.dart';
import 'package:hilody/src/backup/data/import/import_pending.dart';
import 'package:hilody/src/backup/data/import/restore_retry.dart';
import 'package:hilody/src/backup/domain/backup_format.dart';
import 'package:hilody/src/backup/domain/backup_import.dart';
import 'package:hilody/src/backup/state/backup_pending_provider.dart';
import 'package:hilody/src/backup/state/backup_work_provider.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/row_uids.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/edits/track_edits_store.dart';
import 'package:hilody/src/library/data/favorites_repository.dart';
import 'package:hilody/src/library/data/playlists/playlist_entry_writes.dart';
import 'package:hilody/src/library/data/playlists/playlist_repository.dart';
import 'package:hilody/src/library/domain/playlists/playlist_models.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/tags/track_edits.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/data/play_log_writer.dart';

import '../database/support/test_db.dart';
import '../support/async_settle.dart';
import '../support/memory_settings_store.dart';
import 'support/import_lines.dart';
import 'support/rebuild.dart' show Row, insertRow;

const _dav = 'https://nas.example.com/dav';

Row get _folderSource => source('L-old', 'local', {'mount_root': '/music'});
Row get _davSource =>
    source('W-old', 'webdav', {'account': 'me', 'root': _dav});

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
    9,
    10,
    11,
    14,
    15,
    16,
    17,
    18,
    22,
    24,
    26,
    27,
    29,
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
    45,
    46,
    47,
    48,
    49,
    50,
    51,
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

  setUp(() {
    temp = Directory.systemTemp.createTempSync('pending');
    db = openTestDb();
  });
  tearDown(() async {
    await db.close();
    temp.deleteSync(recursive: true);
  });

  File backup(Map<BackupPart, List<Row>> parts) =>
      backupOf(File('${temp.path}/${files++}.zip'), parts);

  Future<BackupImportResult> run(
    File file, {
    AppDatabase? into,
    BackupLimits limits = const BackupLimits(),
  }) => importBackup(
    into ?? db,
    BackupFileReader(file, limits: limits),
    readRules: LibraryReadRules.defaults,
    grouping: AlbumGrouping.defaults,
    androidStorage: false,
  );

  Future<void> retry({
    AppDatabase? of,
    BackupLimits limits = const BackupLimits(),
  }) => retryPending(
    of ?? db,
    readRules: LibraryReadRules.defaults,
    grouping: AlbumGrouping.defaults,
    androidStorage: false,
    limits: limits,
  );

  Future<List<Row>> all(String sql, [AppDatabase? of]) async => [
    for (final row in await (of ?? db).customSelect(sql).get()) row.data,
  ];

  Future<Object?> one(String sql) async =>
      (await all(sql)).single.values.single;

  Future<Object?> held() => one('SELECT count(*) FROM restore_pending');

  Future<int> waiting() => pendingCount(db).getSingle();

  /// A music folder of this device, not scanned yet.
  Future<int> folder(String uid, String root, [AppDatabase? of]) async {
    final id = await addSource(of ?? db, uid: uid);
    await addMount(of ?? db, id, root: root);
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

  Future<void> scanned(int sourceId, [AppDatabase? of]) =>
      (of ?? db).customStatement(
        'UPDATE source_mounts SET last_scan_at = 1 WHERE source_id = ?',
        [sourceId],
      );

  /// The account of [_davSource], added on this device.
  Future<void> addAccount([AppDatabase? of]) async {
    final id = await insertRow(of ?? db, 'sources', {
      'uid': 'W-new',
      'kind': 'webdav',
      'name': 'W-new',
      'account': 'me',
      'root': _dav,
      'added_at': 1,
      'updated_at': 1,
    });
    await insertRow(of ?? db, 'source_mounts', {
      'source_id': id,
      'added_at': 1,
    });
  }

  /// Two songs of the music folder, in a playlist, a favourite and played.
  Map<BackupPart, List<Row>> folderFile() => {
    BackupPart.sources: [_folderSource],
    BackupPart.tracks: [
      song('t1', 'L-old', 'a.mp3'),
      song('t2', 'L-old', 'b.mp3'),
    ],
    BackupPart.playlists: [
      playlist('p1'),
      playlist(favoritesPlaylistUid, {'kind': 'favorites'}),
    ],
    BackupPart.playlistEntries: [
      entry('e2', 'p1', 't2', {'sort_key': 'a0'}),
      entry('e1', 'p1', 't1', {'sort_key': 'a1'}),
      entry('f1', favoritesPlaylistUid, 't1'),
    ],
    BackupPart.plays: [play('h1', 't1'), play('h2', 't2')],
  };

  /// The folder of [folderFile] added here, then scanned.
  Future<void> scanFolder(int id) async {
    await track(id, 'a.mp3');
    await track(id, 'b.mp3');
    await scanned(id);
  }

  Future<List<Object?>> listed() async => [
    for (final row in await all(
      'SELECT t.locator FROM playlist_entries AS e '
      'JOIN playlists AS p ON p.id = e.playlist_id '
      'JOIN tracks AS t ON t.id = e.track_id '
      "WHERE p.uid = 'p1' AND e.deleted_at IS NULL ORDER BY e.sort_key",
    ))
      row['locator'],
  ];

  test('what waits is written when the scan brings the songs', () async {
    final here = await folder('L-new', '/music');
    final result = await run(backup(folderFile()));
    expect(result.waiting, 5);
    expect(await waiting(), 5);
    expect(await listed(), isEmpty);

    await scanFolder(here);
    await retry();

    expect(await listed(), ['b.mp3', 'a.mp3']);
    expect(await one('SELECT count(*) FROM playlist_entries'), 3);
    expect(await one('SELECT count(*) FROM play_log'), 2);
    expect(await one('SELECT count(*) FROM play_stats'), 2);
    expect(await held(), 0);
  });

  test('importing first then scanning ends as importing after', () async {
    // Two folders holding copies of each other, and a folder of the old
    // device that is not here, whose files are found by name.
    final file = backup({
      BackupPart.sources: [
        source('A', 'local', {'mount_root': '/one'}),
        source('B', 'local', {'mount_root': '/two'}),
        source('C', 'local', {'mount_root': '/gone'}),
      ],
      BackupPart.tracks: [
        song('a', 'A', 'x/song.mp3', {'size_bytes': 5}),
        song('b', 'B', 'x/song.mp3', {'size_bytes': 5}),
        song('c', 'C', 'deep/y/moved.mp3', {'size_bytes': 7}),
        song('d', 'A', 'lost.mp3', {'status': 'missing', 'missing_since': 5}),
      ],
      BackupPart.libraryTracks: const [],
      BackupPart.playlists: [playlist('p1')],
      BackupPart.playlistEntries: [
        for (final (i, t) in ['a', 'b', 'c', 'd'].indexed)
          entry('e-$t', 'p1', t, {'sort_key': 'a$i'}),
      ],
      BackupPart.plays: [
        for (final t in ['a', 'b', 'c', 'd']) play('h-$t', t),
      ],
    });
    // The first folder holds a worse copy of the moved file.
    Future<void> scanOne(int id, AppDatabase of) async {
      await track(id, 'x/song.mp3', {'size_bytes': 5}, of);
      await track(id, 'y/moved.mp3', {'size_bytes': 7}, of);
      await scanned(id, of);
    }

    Future<void> scanTwo(int id, AppDatabase of) async {
      await track(id, 'x/song.mp3', {'size_bytes': 5}, of);
      await track(id, 'deep/y/moved.mp3', {'size_bytes': 7}, of);
      await scanned(id, of);
    }

    Future<List<List<Row>>> state(AppDatabase of) async => [
      await all(
        'SELECT m.root, t.locator, t.status FROM tracks AS t '
        'JOIN source_mounts AS m ON m.source_id = t.source_id '
        'ORDER BY m.root, t.locator',
        of,
      ),
      for (final (table, order) in const [
        ('playlist_entries', 'e.uid'),
        ('play_log', 'e.uid'),
      ])
        await all(
          'SELECT e.uid, m.root, t.locator FROM $table AS e '
          'JOIN tracks AS t ON t.id = e.track_id '
          'JOIN source_mounts AS m ON m.source_id = t.source_id '
          'ORDER BY $order',
          of,
        ),
    ];

    final direct = openTestDb();
    addTearDown(direct.close);
    final one = await folder('N1', '/one', direct);
    final two = await folder('N2', '/two', direct);
    await scanOne(one, direct);
    await scanTwo(two, direct);
    await run(file, into: direct);

    final first = await folder('N1', '/one');
    final second = await folder('N2', '/two');
    await run(file);
    await scanOne(first, db);
    await retry();
    await scanTwo(second, db);
    await retry();

    expect(await state(db), await state(direct));
    expect((await state(db))[1], hasLength(4));
    expect((await state(db))[2], hasLength(4));
    expect(await held(), 0);
  });

  const tags = {'title': 'Same', 'artist': 'Ann', 'duration_ms': 3000};

  /// Two songs of two folders of the old device, each with everything the user
  /// can keep about a song. [used] are the ones the user touched.
  Map<BackupPart, List<Row>> copies(
    String a,
    String b, {
    List<String> used = const ['a', 'b'],
    bool bFirst = false,
  }) {
    final songs = [
      song('a', 'A', a, {'size_bytes': 5}),
      song('b', 'B', b, {'size_bytes': 5}),
    ];
    return {
      BackupPart.sources: [
        source('A', 'local', {'mount_root': '/one'}),
        source('B', 'local', {'mount_root': '/two'}),
        _davSource,
      ],
      BackupPart.tracks: bFirst ? songs.reversed.toList() : songs,
      BackupPart.libraryTracks: [for (final t in used) inLibrary(t, 100)],
      BackupPart.playlists: [
        playlist('p1'),
        playlist(favoritesPlaylistUid, {'kind': 'favorites'}),
      ],
      BackupPart.playlistEntries: [
        for (final t in used) entry('e-$t', 'p1', t, {'sort_key': 'a$t'}),
        for (final t in used) entry('f-$t', favoritesPlaylistUid, t),
      ],
      BackupPart.savedItems: [saved('s1', 'W-old', 'al')],
      BackupPart.savedItemTracks: [for (final t in used) savedSong('s1', t)],
      BackupPart.plays: [for (final t in used) play('h-$t', t)],
    };
  }

  /// What the user kept, by the file it ended on, and how much still waits.
  Future<Object> kept(AppDatabase of) async {
    const on =
        'JOIN tracks AS t ON t.id = x.track_id '
        'JOIN source_mounts AS m ON m.source_id = t.source_id';
    Future<List<String>> rows(String what, String from) async => [
      for (final row in await all(
        'SELECT $what AS what, m.root, t.locator FROM $from $on '
        'ORDER BY what, m.root, t.locator',
        of,
      ))
        '${row['what']} ${row['root']}/${row['locator']}',
    ];
    return {
      'library': await rows(
        "''",
        '(SELECT id AS track_id FROM tracks WHERE in_library = 1) AS x',
      ),
      'entries': await rows(
        'p.uid',
        'playlist_entries AS x JOIN playlists AS p ON p.id = x.playlist_id',
      ),
      'plays': await rows('x.uid', 'play_log AS x'),
      'saved': await rows("''", 'saved_item_tracks AS x'),
      'waiting': await pendingCount(of).getSingle(),
    };
  }

  /// [file] imported before any folder, then the folders of [order] added and
  /// scanned one at a time, ends as imported after all of them.
  Future<void> expectAsDirect(
    File file,
    List<(String, String)> order, {
    BackupLimits limits = const BackupLimits(),
    Row more = const {'size_bytes': 5},
  }) async {
    Future<void> add(String root, String locator, AppDatabase of) async {
      final id = await folder('N$root', root, of);
      await track(id, locator, more, of);
      await scanned(id, of);
    }

    final direct = openTestDb();
    addTearDown(direct.close);
    await addAccount(direct);
    for (final (root, locator) in order) {
      await add(root, locator, direct);
    }
    await run(file, into: direct, limits: limits);

    await addAccount();
    await run(file, limits: limits);
    for (final (root, locator) in order) {
      await add(root, locator, db);
      await retry(limits: limits);
      await retry(limits: limits);
    }

    expect(await kept(db), await kept(direct));
  }

  for (final (name, a, b, x, y) in const [
    // X is the path of one song; the other only has its name and size.
    (
      'the same path and the same name',
      '01.mp3',
      '01.mp3',
      ('/one', '01.mp3'),
      ('/two', '01.mp3'),
    ),
    (
      'paths more and less alike',
      'x/01.mp3',
      'y/01.mp3',
      ('/p', 'x/01.mp3'),
      ('/q', 'y/01.mp3'),
    ),
    (
      'paths equally alike',
      '01.mp3',
      '01.mp3',
      ('/p', '01.mp3'),
      ('/q', '01.mp3'),
    ),
  ]) {
    for (final (order, folders) in [
      ('X then Y', [x, y]),
      ('Y then X', [y, x]),
    ]) {
      for (final rows in const [1000, 1]) {
        test('copies with $name, $order, $rows a batch', () async {
          await expectAsDirect(
            backup(copies(a, b, bFirst: rows == 1)),
            folders,
            limits: BackupLimits(batchRows: rows),
          );
        });
      }
    }
  }

  /// The history of a device that has two copies of one song, in /one and
  /// /two, and played only the one in /two, as the app exports it.
  Future<File> exported(
    String a,
    String b,
    Row more, {
    Row unplayed = const {},
  }) async {
    final old = openTestDb();
    addTearDown(old.close);
    await track(await folder('O1', '/one', old), a, {
      ...more,
      ...unplayed,
      'uid': 'old-a',
    }, old);
    final two = await folder('O2', '/two', old);
    final played = await track(two, b, {...more, 'uid': 'old-b'}, old);
    await insertRow(old, 'play_log', {
      'uid': 'h-b',
      'track_id': played,
      'played_at': 500,
      'device_id': 'd',
      'updated_at': 1,
    });
    final file = File('${temp.path}/${files++}.zip');
    await exportBackup(
      old,
      file,
      choices: {BackupChoice.history},
      appVersion: '1',
    );
    return file;
  }

  // The copy never played is scanned first.
  for (final (name, a, b, more) in <(String, String, String, Row)>[
    ('name and size', 'x/01.mp3', 'y/01.mp3', {'size_bytes': 5}),
    ('tags', 'x/a.mp3', 'y/b.mp3', tags),
  ]) {
    test('a copy never played, the same by $name, is exported and holds '
        'its own file', () async {
      await expectAsDirect(await exported(a, b, more), [
        ('/p', a),
        ('/q', b),
      ], more: more);
      expect(await held(), 0);
    });
  }

  for (final status in const ['missing', 'hidden']) {
    test('a $status copy is not exported and holds nothing', () async {
      final file = await exported(
        'x/01.mp3',
        'y/01.mp3',
        {'size_bytes': 5},
        unplayed: {'status': status, 'missing_since': 5},
      );
      final here = await folder('N1', '/p');
      await track(here, 'x/01.mp3', {'size_bytes': 5});
      await scanned(here);
      await run(file);
      expect(await all('SELECT uid FROM play_log'), hasLength(1));
      expect(await waiting(), 0);
    });
  }

  test('an edited copy is exported by the tags of its file', () async {
    final old = openTestDb();
    addTearDown(old.close);
    final one = await folder('O1', '/one', old);
    await track(one, 'a.mp3', {...tags, 'title': 'Mine', 'uid': 'old-a'}, old);
    await upsertTrackEdit(
      old,
      trackUid: 'old-a',
      edits: TrackEdits({TrackEditField.title: 'Mine'}),
      source: TrackSource(title: 'Same', artists: ['Ann']),
      sourceKind: 'file',
      now: 1,
    );
    final two = await folder('O2', '/two', old);
    await insertRow(old, 'play_log', {
      'uid': 'h-b',
      'track_id': await track(two, 'b.mp3', {...tags, 'uid': 'old-b'}, old),
      'played_at': 500,
      'device_id': 'd',
      'updated_at': 1,
    });
    final file = File('${temp.path}/${files++}.zip');
    // Without the edits box, so only the tracks part can bring the copy.
    await exportBackup(
      old,
      file,
      choices: {BackupChoice.history},
      appVersion: '1',
    );

    final here = await folder('N1', '/p');
    await track(here, 'c.mp3', tags);
    await scanned(here);
    await run(file);
    await retry();
    expect(await all('SELECT uid FROM play_log'), isEmpty);
    expect(await waiting(), 1);
  });

  test('with one copy on the device the other one keeps waiting', () async {
    final file = copies('01.mp3', '01.mp3');
    await addAccount();
    await run(backup(file));
    final here = await folder('N1', '/one');
    await track(here, '01.mp3', {'size_bytes': 5});
    await scanned(here);
    await retry();
    final once = await kept(db);
    await retry();
    await retry();
    await run(backup(file));
    await retry();

    expect(await kept(db), once);
    expect(await waiting(), 5);
    expect(await all('SELECT locator FROM tracks'), [
      {'locator': '01.mp3'},
    ]);
    expect(await all('SELECT uid FROM play_log'), [
      {'uid': 'h-a'},
    ]);
  });

  test('a lost song that lost its file is not created meanwhile', () async {
    // Its folder is here, so waiting is all that keeps it from being created.
    final here = await folder('N1', '/one');
    await track(here, '01.mp3', {'size_bytes': 5});
    await scanned(here);
    Future<void> onlyTheFile() async =>
        expect(await all('SELECT locator FROM tracks'), [
          {'locator': '01.mp3'},
        ]);

    await run(
      backup({
        BackupPart.sources: [
          source('A', 'local', {'mount_root': '/one'}),
        ],
        BackupPart.tracks: [
          song('here-$here-01.mp3', 'A', '01.mp3'),
          song('b', 'A', 'x/01.mp3', {
            'size_bytes': 5,
            'status': 'missing',
            'missing_since': 5,
          }),
        ],
        BackupPart.plays: [play('h-b', 'b')],
      }),
    );
    await onlyTheFile();
    await retry();
    await onlyTheFile();
    expect(await waiting(), 1);
  });

  test('a song that is here already keeps its file from a copy', () async {
    // Another folder is not scanned yet: only the exact song is found now.
    final one = await folder('N1', '/one');
    await track(one, '01.mp3', {'size_bytes': 5});
    await scanned(one);
    final other = await folder('N3', '/three');
    await run(backup(copies('01.mp3', '01.mp3')));
    await scanned(other);
    await retry();
    expect(await all('SELECT uid FROM play_log'), [
      {'uid': 'h-a'},
    ]);
  });

  // /one holds the file of A, /q a copy that neither of the two songs is.
  for (final (by, a, b, other, more) in <(String, String, String, String, Row)>[
    ('name', '01.mp3', '01.mp3', '01.mp3', {'size_bytes': 5}),
    ('tags', 'a.mp3', 'b.mp3', 'c.mp3', tags),
  ]) {
    test('a song lost before by its $by still counts against '
        'the others', () async {
      await run(
        backup({
          BackupPart.sources: [
            source('A', 'local', {'mount_root': '/one'}),
            source('B', 'local', {'mount_root': '/two'}),
          ],
          BackupPart.tracks: [song('a', 'A', a, more), song('b', 'B', b, more)],
          BackupPart.plays: [play('h-a', 'a'), play('h-b', 'b')],
        }),
      );
      for (final (uid, root, locator) in [
        ('N1', '/one', a),
        ('N3', '/q', other),
      ]) {
        final id = await folder(uid, root);
        await track(id, locator, more);
        await scanned(id);
        await retry();
      }
      expect(await all('SELECT uid FROM play_log'), [
        {'uid': 'h-a'},
      ]);
    });
  }

  // One file of this device, and two songs of the old one that name it in
  // different ways, so only what the loser remembers keeps it off later.
  for (final (name, first, second) in <(String, Row, Row)>[
    (
      'its name, lost by its tags',
      song('a', 'A', 'one.mp3', {'size_bytes': 5}),
      song('b', 'A', 'two.mp3', tags),
    ),
    (
      'its uid, lost by its name',
      song('here-1-one.mp3', 'A', 'other.mp3'),
      song('b', 'A', 'one.mp3', {'size_bytes': 5}),
    ),
  ]) {
    test('a file lost to $name is never taken later', () async {
      final here = await folder('N1', '/p');
      await track(here, 'one.mp3', {'size_bytes': 5, ...tags});
      await scanned(here);
      Map<BackupPart, List<Row>> file(List<Row> songs) => {
        BackupPart.sources: [
          source('A', 'local', {'mount_root': '/one'}),
        ],
        BackupPart.tracks: songs,
        BackupPart.plays: [
          for (final s in songs) play('h-${s['uid']}', s['uid']! as String),
        ],
      };
      Future<void> onlyFirst() async =>
          expect(await all('SELECT uid FROM play_log'), [
            {'uid': 'h-${first['uid']}'},
          ]);

      await run(backup(file([first, second])));
      await onlyFirst();
      await retry();
      await onlyFirst();
      // A later file without the other song.
      await run(backup(file([second])));
      await retry();
      await onlyFirst();
      expect(await waiting(), 1);
    });
  }

  test('a failure while attaching loses and repeats nothing', () async {
    final here = await folder('L-new', '/music');
    await run(backup(folderFile()));
    await scanFolder(here);
    const small = BackupLimits(batchRows: 1);

    await db.customStatement(
      'CREATE TRIGGER boom BEFORE INSERT ON playlist_entries '
      "WHEN new.uid = 'e1' BEGIN SELECT RAISE(ABORT, 'boom'); END",
    );
    await expectLater(retry(limits: small), throwsA(anything));
    expect(await one('SELECT count(*) FROM playlist_entries'), 0);
    expect(await waiting(), 5);
    await db.customStatement('DROP TRIGGER boom');

    // Between two batches of history.
    await db.customStatement(
      'CREATE TRIGGER boom BEFORE INSERT ON play_log '
      "WHEN new.uid = 'h2' BEGIN SELECT RAISE(ABORT, 'boom'); END",
    );
    await expectLater(retry(limits: small), throwsA(anything));
    expect(await one('SELECT count(*) FROM play_log'), 1);
    expect(await waiting(), 1);
    await db.customStatement('DROP TRIGGER boom');

    await retry(limits: small);
    expect(await one('SELECT count(*) FROM play_log'), 2);
    expect(await one('SELECT count(*) FROM playlist_entries'), 3);
    expect(await held(), 0);
  });

  test('history that was cleared does not come back', () async {
    final here = await folder('L-new', '/music');
    await run(backup(folderFile()));
    await PlayLogWriter(db).deleteRange();
    expect(await waiting(), 3);

    await scanFolder(here);
    await retry();
    expect(await one('SELECT count(*) FROM play_log'), 0);
    expect(await held(), 0);
  });

  test('clearing a range keeps the waiting plays outside it', () async {
    await folder('L-new', '/music');
    await run(
      backup({
        ...folderFile(),
        BackupPart.plays: [
          play('h1', 't1', {'played_at': 100}),
          play('h2', 't1', {'played_at': 200}),
        ],
      }),
    );
    await PlayLogWriter(db).deleteRange(from: 150, to: 300);
    expect(
      await all("SELECT row_key FROM restore_pending WHERE part = 'plays'"),
      [
        {'row_key': 'h1'},
      ],
    );
  });

  test('entries of a playlist removed meanwhile are dropped', () async {
    final here = await folder('L-new', '/music');
    await run(backup(folderFile()));
    expect(await PlaylistRepository(db).deletePlaylist('p1'), isTrue);
    // The song of the removed entry is still to be found.
    await track(here, 'a.mp3');
    await scanned(here);
    await retry();
    expect(
      await all(
        'SELECT row_key FROM restore_pending '
        "WHERE part IN ('playlist_entries', 'plays') ORDER BY row_key",
      ),
      [
        {'row_key': 'h2'},
      ],
    );
  });

  const favoriteEntries =
      'SELECT count(*) FROM playlist_entries AS e '
      'JOIN playlists AS p ON p.id = e.playlist_id '
      "WHERE p.uid = '$favoritesPlaylistUid'";

  Future<List<String>> favoriteUids() async => [
    for (final row in await all(
      'SELECT e.uid FROM playlist_entries AS e '
      'JOIN playlists AS p ON p.id = e.playlist_id '
      "WHERE p.uid = '$favoritesPlaylistUid' AND e.deleted_at IS NULL",
    ))
      row['uid']! as String,
  ];

  Future<PlaylistRemoval> unlist() async => (await PlaylistRepository(
    db,
    now: () => 10,
  ).removeEntries(favoritesPlaylistUid, await favoriteUids()))!;

  // Every way the app takes a heart back.
  for (final (name, takeBack) in <(String, Future<void> Function(TrackId))>[
    (
      'the heart button',
      (id) => FavoritesRepository(db).setFavorite([id], false),
    ),
    (
      'a removal that was not undone',
      (_) async => PlaylistRepository(db).commitRemoval(await unlist()),
    ),
    (
      'the cleanup of removed entries',
      (_) async {
        await unlist();
        await purgeRemovedPlaylistEntries(db, before: 20);
      },
    ),
  ]) {
    test('a heart taken back by $name stays taken back', () async {
      final here = await folder('L-new', '/music');
      await run(backup(folderFile()));
      // The scan shows the song before the import's heart is written.
      final id = TrackId(await track(here, 'a.mp3'));
      await FavoritesRepository(db).setFavorite([id], true);
      await takeBack(id);

      await track(here, 'b.mp3');
      await scanned(here);
      await retry();
      expect(await favoriteUids(), isEmpty);
      expect(await held(), 0);

      // Nothing waits any more: the cleanup takes the tombstone.
      await purgeRemovedPlaylistEntries(
        db,
        before: DateTime.now().millisecondsSinceEpoch + 1,
      );
      expect(await one(favoriteEntries), 0);
    });
  }

  test('with no heart waiting a removed one leaves no trace', () async {
    final here = await folder('L-new', '/music');
    final id = TrackId(await track(here, 'a.mp3'));
    final favorites = FavoritesRepository(db);
    await favorites.setFavorite([id], true);
    await favorites.setFavorite([id], false);
    expect(await one(favoriteEntries), 0);
  });

  test('a play whose song is still missing is not rewritten', () async {
    final here = await folder('L-new', '/music');
    await run(backup(folderFile()));
    await db.customStatement(
      'CREATE TRIGGER untouched BEFORE UPDATE ON restore_pending '
      "WHEN old.part = 'plays' BEGIN SELECT RAISE(ABORT, 'rewritten'); END",
    );
    await track(here, 'a.mp3');
    await scanned(here);
    await retry();
    expect(await one('SELECT count(*) FROM play_log'), 1);
  });

  test('songs of the folders are read only when a folder line waits', () async {
    final seen = _Statements();
    final logged = AppDatabase(
      NativeDatabase.memory(setup: configureConnection).interceptWith(seen),
    );
    addTearDown(logged.close);
    bool read() =>
        seen.sql.any((s) => s.contains('INSERT INTO restore_tracks'));
    Future<void> importThenRetry(Row from, String status) async {
      await run(
        backup({
          BackupPart.sources: [from],
          BackupPart.tracks: [
            song('t-$status', from['uid']! as String, 'a.mp3', {
              'status': status,
            }),
          ],
          BackupPart.plays: [play('h-$status', 't-$status')],
        }),
        into: logged,
      );
      seen.sql.clear();
      await retry(of: logged);
    }

    await importThenRetry(_davSource, 'remote');
    expect(read(), isFalse);
    await importThenRetry(_folderSource, 'present');
    expect(read(), isTrue);
  });

  test('a song of a folder removed on the old device waits for a folder '
      'to be added', () async {
    await run(
      backup({
        BackupPart.sources: [
          source('X-old', 'local', {
            'mount_root': '/music/sub',
            'deleted_at': 9,
          }),
        ],
        BackupPart.tracks: [
          song('t1', 'X-old', 'a.mp3', {'status': 'hidden', 'size_bytes': 5}),
        ],
        BackupPart.playlists: [playlist('p1')],
        BackupPart.playlistEntries: [entry('e1', 'p1', 't1')],
      }),
    );
    expect(await all('SELECT * FROM tracks'), isEmpty);

    final here = await folder('L-new', '/music');
    await track(here, 'sub/a.mp3', {'size_bytes': 5});
    await scanned(here);
    await retry();
    expect(await listed(), ['sub/a.mp3']);
  });

  test('a failed import still counts what waits', () async {
    await folder('L-new', '/music');
    final counts = <int>[];
    final sub = pendingCount(db).watchSingle().listen(counts.add);
    addTearDown(sub.cancel);
    await until(() => counts.isNotEmpty, what: 'the first count');
    await db.customStatement(
      'CREATE TRIGGER boom BEFORE INSERT ON restore_pending '
      "WHEN new.row_key = 'h2' BEGIN SELECT RAISE(ABORT, 'boom'); END",
    );
    final result = await run(
      backup(folderFile()),
      limits: const BackupLimits(batchRows: 1),
    );
    expect(result.status, BackupImportStatus.partial);
    // The first play was written after the library part told its tables.
    await until(() => counts.last == 4, what: 'the play before the failure');
  });

  test('a failed retry still counts what was written', () async {
    final here = await folder('L-new', '/music');
    await run(backup(folderFile()));
    await scanFolder(here);
    final counts = <int>[];
    final sub = pendingCount(db).watchSingle().listen(counts.add);
    addTearDown(sub.cancel);
    await until(() => counts.isNotEmpty, what: 'the first count');
    await db.customStatement(
      'CREATE TRIGGER boom BEFORE INSERT ON play_log '
      "WHEN new.uid = 'h2' BEGIN SELECT RAISE(ABORT, 'boom'); END",
    );
    await expectLater(
      retry(limits: const BackupLimits(batchRows: 1)),
      throwsA(anything),
    );
    await until(() => counts.last == 1, what: 'the play left');
  });

  test('importing the same file again keeps one line of each', () async {
    await folder('L-new', '/music');
    final file = backup(folderFile());
    await run(file);
    final first = await held();
    await run(file);
    expect(await held(), first);
    expect(await waiting(), 5);
  });

  test('a later file wins over an earlier one', () async {
    Map<BackupPart, List<Row>> file(String title, String key) => {
      BackupPart.sources: [_davSource],
      BackupPart.tracks: [
        song('t1', 'W-old', 'a.mp3', {'status': 'remote', 'title': title}),
      ],
      BackupPart.playlists: [playlist('p1')],
      BackupPart.playlistEntries: [
        entry('e1', 'p1', 't1', {'sort_key': key}),
      ],
    };
    await run(backup(file('Old', 'a0')));
    await run(backup(file('New', 'a5')));
    await addAccount();
    await retry();
    expect(await all('SELECT title FROM tracks'), [
      {'title': 'New'},
    ]);
    expect(await all('SELECT sort_key FROM playlist_entries'), [
      {'sort_key': 'a5'},
    ]);
  });

  test('a favourite of an account comes when the account is added', () async {
    await run(
      backup({
        BackupPart.sources: [_davSource],
        BackupPart.tracks: [
          song('t1', 'W-old', 'a.mp3', {'status': 'remote'}),
        ],
        BackupPart.playlists: [
          playlist(favoritesPlaylistUid, {'kind': 'favorites'}),
        ],
        BackupPart.playlistEntries: [entry('f1', favoritesPlaylistUid, 't1')],
      }),
    );
    expect(await waiting(), 1);
    await addAccount();
    await retry();
    expect(await one('SELECT count(*) FROM playlist_entries'), 1);
    expect(await held(), 0);
  });

  test('a saved album comes when its account is added', () async {
    await run(
      backup({
        BackupPart.sources: [_davSource],
        BackupPart.savedItems: [saved('s1', 'W-old', 'al')],
      }),
    );
    expect(await waiting(), 1);
    await addAccount();
    await retry();
    expect(await all('SELECT remote_id FROM saved_items'), [
      {'remote_id': 'al'},
    ]);
    expect(await held(), 0);
  });

  test('the songs of a saved album find it in a later run', () async {
    await run(
      backup({
        BackupPart.sources: [_davSource, _folderSource],
        BackupPart.tracks: [song('t1', 'L-old', 'a.mp3')],
        BackupPart.savedItems: [saved('s1', 'W-old', 'al')],
        BackupPart.savedItemTracks: [savedSong('s1', 't1')],
      }),
    );
    // The album first, the song after.
    await addAccount();
    await retry();
    expect(await one('SELECT count(*) FROM saved_items'), 1);
    expect(await waiting(), 1);
    final here = await folder('L-new', '/music');
    await track(here, 'a.mp3');
    await scanned(here);
    await retry();
    expect(await one('SELECT count(*) FROM saved_item_tracks'), 1);
    expect(await held(), 0);
  });

  test('a batch read back stays within its bytes', () async {
    await folder('L-new', '/music');
    await run(backup(folderFile()));
    var after = 0;
    var batches = 0;
    while (true) {
      final batch = await pendingBatch(
        db,
        BackupPart.plays,
        after,
        const BackupLimits(batchBytes: 10),
      );
      if (batch == null) break;
      expect(batch.ids, hasLength(1));
      after = batch.ids.last;
      batches++;
    }
    expect(batches, 2);
  });

  test('a cursor written by a sync is no new state', () async {
    final here = await folder('L-new', '/music');
    final states = <String>[];
    final sub = sourceStates(db).listen(states.add);
    addTearDown(sub.cancel);
    await until(() => states.length == 1, what: 'the first state');

    Future<void> set(String column, int value) => db.customUpdate(
      'UPDATE source_mounts SET $column = $value WHERE source_id = $here',
      updates: {db.sourceMounts},
    );
    await set('scan_cursor', 1);
    await pumpEventQueue();
    await set('last_scan_at', 9);
    await until(() => states.last.contains('9'), what: 'the finished scan');
    expect(states, hasLength(2));
  });

  test('the app writes what waits, but not over an import', () async {
    final here = await folder('L-new', '/music');
    await run(backup(folderFile()));
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        backupRetryDelayProvider.overrideWithValue(
          const Duration(milliseconds: 10),
        ),
      ],
    );
    addTearDown(container.dispose);
    final work = container.read(backupWorkProvider.notifier);
    expect(work.take(BackupWork.import), isTrue);
    container.listen(backupRetryProvider, (_, _) {});

    await scanFolder(here);
    db.markTablesUpdated({db.sourceMounts});
    // reuse-ok: test-real-sleep: negative-wait: the retry must not run over the import; the count check follows
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(await waiting(), 5);

    work.release();
    await until(() async => await waiting() == 0, what: 'the retry');
    expect(await listed(), ['b.mp3', 'a.mp3']);
  });

  test('a retry that fails lets go of the work', () async {
    final here = await folder('L-new', '/music');
    await run(backup(folderFile()));
    await scanFolder(here);
    await db.customStatement(
      'CREATE TRIGGER boom BEFORE INSERT ON playlist_entries '
      "BEGIN SELECT RAISE(ABORT, 'boom'); END",
    );
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        backupRetryDelayProvider.overrideWithValue(Duration.zero),
      ],
    );
    addTearDown(container.dispose);
    final works = <BackupWork?>[];
    container.listen(backupWorkProvider, (_, next) => works.add(next));
    container.listen(backupRetryProvider, (_, _) {});
    await until(() => works.length == 2, what: 'the failed retry to end');
    expect(works, [BackupWork.retry, null]);
  });
}

/// Every statement run through `customStatement`.
class _Statements extends QueryInterceptor {
  final sql = <String>[];

  @override
  Future<void> runCustom(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    sql.add(statement);
    return executor.runCustom(statement, args);
  }
}
