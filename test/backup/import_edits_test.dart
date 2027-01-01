import 'package:hilody/src/foundation/undo_break.dart';

import 'dart:io';

import 'package:drift/drift.dart'
    show ApplyInterceptor, BatchedStatements, QueryExecutor, QueryInterceptor;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/backup/data/backup_exporter.dart';
import 'package:hilody/src/backup/data/backup_file_reader.dart';
import 'package:hilody/src/backup/data/import/backup_importer.dart';
import 'package:hilody/src/backup/data/import/import_pending.dart';
import 'package:hilody/src/backup/data/import/restore_retry.dart';
import 'package:hilody/src/backup/domain/backup_format.dart';
import 'package:hilody/src/backup/domain/backup_import.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/folder_exclusion.dart';
import 'package:hilody/src/database/remote_library_folders.dart';
import 'package:hilody/src/database/row_uids.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/library/data/edits/track_edits_service.dart';
import 'package:hilody/src/library/data/edits/track_edits_store.dart';
import 'package:hilody/src/library/data/edits/track_rebuilder.dart';
import 'package:hilody/src/library/data/membership/membership_repository.dart';
import 'package:hilody/src/library/data/scan/album_resolve_pass.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/tags/track_edit_op.dart';
import 'package:hilody/src/library/domain/tags/track_edits.dart';
import 'package:hilody/src/lyrics/data/lyrics_choice_store.dart';
import 'package:hilody/src/lyrics/data/online/reject_store.dart';
import 'package:hilody/src/lyrics/data/reading/reading_prefs_store.dart';
import 'package:hilody/src/lyrics/data/translation/translation_prefs_store.dart';
import 'package:hilody/src/lyrics/domain/reading/reading_prefs.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/edits/plugin_track_rebuilder.dart';
import 'package:hilody/src/playback/data/db_song_speed_store.dart';
import 'package:hilody/src/plugins/domain/package/translate_spec.dart'
    show translationLanguageCodes;

import '../database/support/test_db.dart';
import '../support/memory_settings_store.dart';
import 'support/import_lines.dart';
import 'support/rebuild.dart' show Row, insertRow;

const _dav = 'https://nas.example.com/dav';
final _plugin = sourceUidForRemote('plugin', null, 'plug');

LibraryReadRules get _rules => LibraryReadRules.defaults;

Row get _folderSource => source('L-old', 'local', {'mount_root': '/music'});
Row get _davSource =>
    source('W-old', 'webdav', {'account': 'me', 'root': _dav});

String _edits(Map<TrackEditField, String?> fields) =>
    (encodeTrackEdits(TrackEdits(fields)) as Ok<String, Object?>).value;

Row _editLine(
  String track,
  Map<TrackEditField, String?> fields, {
  int version = trackEditsCodecVersion,
}) => {
  'track': track,
  'edits': _edits(fields),
  'source_kind': 'file',
  'version': version,
  'updated_at': 100,
};

Row _folderLine(String from, String key) => {
  'uid': 'x-$from-$key',
  'source': from,
  'folder_key': key,
  'display_path': key,
  'added_at': 1,
  'updated_at': 1,
};

void main() {
  // The tests once per break, so that no break hides another: group `break 0`
  // is the control and must stay green.
  for (final number in const [
    0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 23, 24, 25, //
    40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, //
    75, 76, 77, 78, 79, 80, 81, 82,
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
  late MemorySettingsStore settings;
  var files = 0;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('edits');
    db = openTestDb();
    settings = MemorySettingsStore();
  });
  tearDown(() async {
    await db.close();
    temp.deleteSync(recursive: true);
  });

  File backup(Map<BackupPart, List<Row>> parts) =>
      backupOf(File('${temp.path}/${files++}.zip'), parts);

  final regrouped = <Set<String>>[];
  setUp(regrouped.clear);
  Future<void> regroup(Set<String> titles) async {
    regrouped.add(titles);
    await albumResolvePass(
      db,
      grouping: AlbumGrouping.defaults,
      baseTitleKeys: titles,
    );
  }

  Future<BackupImportResult> run(File file, {bool cloudFolders = true}) =>
      importBackup(
        db,
        BackupFileReader(file),
        settings: settings,
        readRules: _rules,
        grouping: AlbumGrouping.defaults,
        androidStorage: false,
        regroup: regroup,
        cloudFolders: cloudFolders,
      );

  Future<void> retry() => retryPending(
    db,
    settings: settings,
    readRules: _rules,
    grouping: AlbumGrouping.defaults,
    androidStorage: false,
    regroup: regroup,
  );

  Future<List<Row>> all(String sql, [AppDatabase? of]) async => [
    for (final row in await (of ?? db).customSelect(sql).get()) row.data,
  ];

  Future<Object?> one(String sql) async =>
      (await all(sql)).single.values.single;

  /// A music folder, not scanned yet.
  Future<int> folder(String uid, [AppDatabase? of]) async {
    final id = await addSource(of ?? db, uid: uid);
    await addMount(of ?? db, id, root: '/music');
    return id;
  }

  Future<void> scanned(int sourceId) => db.customStatement(
    'UPDATE source_mounts SET last_scan_at = 1 WHERE source_id = ?',
    [sourceId],
  );

  /// A WebDAV account, added as the app adds it: no scan yet.
  Future<int> account(String uid, [AppDatabase? of]) async {
    final id = await insertRow(of ?? db, 'sources', {
      'uid': uid,
      'kind': 'webdav',
      'name': uid,
      'account': 'me',
      'root': _dav,
      'added_at': 1,
      'updated_at': 1,
    });
    await insertRow(of ?? db, 'source_mounts', {
      'source_id': id,
      'added_at': 1,
    });
    return id;
  }

  /// A song whose tags were read.
  Future<int> track(
    int sourceId,
    String locator, [
    Row more = const {},
    AppDatabase? of,
  ]) async {
    final id = await insertRow(of ?? db, 'tracks', {
      'uid': 'here-$sourceId-$locator',
      'source_id': sourceId,
      'locator': locator,
      'rel_path': locator,
      'title': 'T $locator',
      'artist': 'Ann',
      'album': 'Alb',
      'tags_version': 1,
      'added_at': 1,
      'updated_at': 1,
      ...more,
    });
    await insertRow(of ?? db, 'track_artists', {
      'track_id': id,
      'artist_key': 'ann',
      'artist_name': 'Ann',
      'position': 0,
    });
    return id;
  }

  TrackEditsService editor(AppDatabase of) {
    final tags = TagTrackRebuilder(() => _rules);
    final plugin = PluginTrackRebuilder(
      () => _rules,
      () => AlbumGrouping.defaults,
    );
    return TrackEditsService(
      db: of,
      rebuilderOf: (kind) => kind == 'plugin' ? plugin : tags,
      grouping: () => AlbumGrouping.defaults,
      runLibraryPasses: (_) async {},
      traitsOf: (_) => null,
      now: () => 9000,
    );
  }

  Future<void> edit(
    AppDatabase of,
    int id, {
    Map<TrackEditField, String?> set = const {},
    Set<TrackEditField> unlock = const {},
  }) async {
    final saved = await editor(of)
        .save([TrackEditOp(TrackId(id), set: set, unlock: unlock)]);
    expect(saved.saved, isNotEmpty);
  }

  Future<int> idOf(String locator) async =>
      await one("SELECT id FROM tracks WHERE locator = '$locator'") as int;

  /// A device that used everything this import brings.
  Future<AppDatabase> oldDevice() async {
    final old = openTestDb();
    addTearDown(old.close);
    final local = await folder('L-old', old);
    final dav = await account('W-old', old);
    final plugin = await addSource(
      old,
      uid: _plugin,
      kind: 'plugin',
      root: 'plug',
    );
    Row uid(String from, String locator) => {'uid': trackUid(from, locator)};
    final a = TrackId(await track(local, 'a.mp3', uid('L-old', 'a.mp3'), old));
    final lost = await track(local, 'lost.mp3', {
      ...uid('L-old', 'lost.mp3'),
      'status': 'missing',
      'missing_since': 5,
    }, old);
    await track(local, 'ring/tone.mp3', uid('L-old', 'ring/tone.mp3'), old);
    final web = await track(dav, 'Nhac/w.mp3', {
      ...uid('W-old', 'Nhac/w.mp3'),
      'status': 'remote',
      'in_library': 1,
    }, old);
    final online = await track(plugin, 'p1', {
      ...uid(_plugin, 'p1'),
      'status': 'remote',
      'in_library': 1,
    }, old);

    await old.customStatement(
      'UPDATE tracks SET rating = 80, rating_updated_at = 100, '
      'lyrics_offset_ms = -250, lyrics_offset_updated_at = 200 WHERE id = ?',
      [a.value],
    );
    await MembershipRepository(old).exclude([TrackId(lost)], 300);
    await DbSongSpeedStore(
      old,
      now: () => DateTime.fromMillisecondsSinceEpoch(400),
    ).set(a, 1.25);
    await setLyricsOff(old, a, now: 500);
    await insertRow(old, 'lyrics_pins', {
      'track_id': a.value,
      'uid': lyricsPinUid(trackUid('L-old', 'a.mp3')),
      'provider_id': 'prov',
      'provider_name': 'Prov',
      'remote_id': 'r1',
      'synced_text': '[00:01.00]la',
      'plain_text': 'la',
      'instrumental': 0,
      'romanized_text': 'ra',
      'romanized_language': 'ja',
      'ruby_json': '{}',
      'remote_duration_ms': 1000,
      'pinned_at': 600,
      'updated_at': 600,
    });
    await RejectStore(old)
        .add(a, providerId: 'prov', remoteId: 'r2', contentHash: 'h', now: 700);
    await ReadingPrefsStore(old).setOverride(
      a,
      TrackReadingOverride(
        enabled: true,
        style: readingStyleNames.first,
        source: ReadingSourceMode.onDeviceOnly,
      ),
      now: 800,
    );
    await TranslationPrefsStore(old)
        .setTarget(a, translationLanguageCodes.first, now: 900);
    await edit(old, web, set: {TrackEditField.title: 'My web'});
    await edit(old, online, set: {TrackEditField.album: 'My album'});
    await applyFolderExclusion(
      old,
      sourceId: local,
      folderKey: 'ring',
      displayPath: 'ring',
      now: 1000,
    );
    await addRemoteLibraryFolder(old, dav, 'Nhac', 'Nhac', 1100);
    return old;
  }

  Future<File> exported(AppDatabase of) async {
    final target = File('${temp.path}/${files++}.zip');
    await exportBackup(
      of,
      target,
      choices: BackupChoice.values.toSet(),
      appVersion: '1',
      customCovers: temp,
      settings: MemorySettingsStore(),
      now: DateTime.fromMillisecondsSinceEpoch(20000),
    );
    return target;
  }

  /// What the user set, by the path of the song: ids and uids differ.
  Future<List<List<Row>>> state(AppDatabase of) async {
    Future<List<Row>> song(String table, String columns) => all(
      'SELECT t.locator, $columns FROM $table AS x '
      'JOIN tracks AS t ON t.id = x.track_id ORDER BY t.locator',
      of,
    );
    return [
      await song('song_speeds', 'x.speed_pct, x.updated_at'),
      await song('track_lyrics_choices', 'x.mode, x.updated_at'),
      await song(
        'lyrics_pins',
        'x.provider_id, x.provider_name, x.remote_id, x.synced_text, '
            'x.plain_text, x.instrumental, x.romanized_text, '
            'x.romanized_language, x.ruby_json, x.remote_duration_ms, '
            'x.pinned_at, x.updated_at',
      ),
      await song(
        'lyrics_rejects',
        'x.provider_id, x.remote_id, x.content_hash, x.rejected_at',
      ),
      await song(
        'track_reading_prefs',
        'x.enabled, x.style, x.source, x.updated_at',
      ),
      await song('track_translation_prefs', 'x.target_lang, x.updated_at'),
      await all(
        'SELECT locator, status, title, artist, album, rating, '
        'rating_updated_at, lyrics_offset_ms, lyrics_offset_updated_at, '
        'excluded_at FROM tracks ORDER BY locator',
        of,
      ),
      await all(
        'SELECT t.locator, e.edits, e.source, e.source_kind, e.version, '
        'e.updated_at FROM track_edits AS e '
        'JOIN tracks AS t ON t.uid = e.track_uid ORDER BY t.locator',
        of,
      ),
      for (final table in const ['excluded_folders', 'remote_library_folders'])
        await all(
          'SELECT c.kind, f.folder_key, f.display_path FROM $table AS f '
          'JOIN sources AS c ON c.id = f.source_id '
          'WHERE f.deleted_at IS NULL ORDER BY f.folder_key',
          of,
        ),
    ];
  }

  /// The files of the old folder, found here by a scan.
  Future<void> scan(int sourceId, {String ring = 'present'}) async {
    await track(sourceId, 'a.mp3');
    await track(sourceId, 'ring/tone.mp3', {'status': ring});
    await scanned(sourceId);
  }

  Future<Map<String, List<Row>>> snapshot() async => {
    for (final table in const [
      'tracks',
      'track_edits',
      'song_speeds',
      'track_lyrics_choices',
      'lyrics_pins',
      'lyrics_rejects',
      'track_reading_prefs',
      'track_translation_prefs',
      'excluded_folders',
      'remote_library_folders',
      'source_mounts',
      'restore_pending',
    ])
      table: await all('SELECT * FROM $table ORDER BY rowid'),
  };

  test('a round trip brings back what was set, and once', () async {
    final old = await oldDevice();
    final want = await state(old);
    // A column left empty here would not be checked.
    for (final rows in want.take(6)) {
      expect(rows.single.values, everyElement(isNotNull));
    }
    final file = await exported(old);
    await scan(await folder('L-new'));
    await account('W-new');

    final result = await run(file);
    expect(result.status, BackupImportStatus.done);
    expect((result.invalid, result.waiting), (0, 0));
    expect(await state(db), want);
    expect((result.counts.excludedFolders, result.counts.cloudFolders), (1, 1));
    expect(
      await one('SELECT uid FROM lyrics_pins'),
      lyricsPinUid('here-1-a.mp3'),
    );

    final before = await snapshot();
    expect((await run(file)).status, BackupImportStatus.nothingNew);
    expect(await snapshot(), before);
  });

  test('importing first then scanning ends as importing after', () async {
    final old = await oldDevice();
    final want = await state(old);
    final file = await exported(old);
    expect((await run(file)).waiting, greaterThan(0));

    final here = await folder('L-new');
    await account('W-new');
    await retry();
    // A scan hides what is in an excluded folder.
    await scan(here, ring: 'hidden');
    await retry();

    expect(await state(db), want);
    expect(await one('SELECT count(*) FROM restore_pending'), 0);
  });

  test('the later change wins, whichever side made it', () async {
    final here = await folder('L-new');
    final a = await track(here, 'a.mp3');
    final b = await track(here, 'b.mp3');
    await scanned(here);
    await db.customStatement(
      'UPDATE tracks SET rating = 10, rating_updated_at = 200, '
      'lyrics_offset_ms = 9, lyrics_offset_updated_at = 200',
    );
    final speeds = DbSongSpeedStore(
      db,
      now: () => DateTime.fromMillisecondsSinceEpoch(200),
    );
    await speeds.set(TrackId(a), 1.5);
    await speeds.set(TrackId(b), 1.5);

    await run(
      backup({
        BackupPart.sources: [_folderSource],
        BackupPart.tracks: [
          song('a', 'L-old', 'a.mp3'),
          song('b', 'L-old', 'b.mp3'),
        ],
        BackupPart.trackUser: [
          {
            'track': 'a',
            'rating': 80,
            'rating_updated_at': 100,
            'lyrics_offset_ms': 5,
            'lyrics_offset_updated_at': 300,
          },
          {
            'track': 'b',
            'rating': 80,
            'rating_updated_at': 300,
            'lyrics_offset_ms': 5,
            'lyrics_offset_updated_at': 100,
          },
        ],
        BackupPart.songSpeeds: [
          {'track': 'a', 'speed_pct': 75, 'updated_at': 100},
          {'track': 'b', 'speed_pct': 75, 'updated_at': 300},
        ],
      }),
    );

    expect(
      await all(
        'SELECT t.rating, t.lyrics_offset_ms, s.speed_pct FROM tracks AS t '
        'JOIN song_speeds AS s ON s.track_id = t.id ORDER BY t.locator',
      ),
      [
        {'rating': 10, 'lyrics_offset_ms': 5, 'speed_pct': 150},
        {'rating': 80, 'lyrics_offset_ms': 9, 'speed_pct': 75},
      ],
    );
  });

  Map<BackupPart, List<Row>> excludedSong() => {
    BackupPart.sources: [_folderSource],
    BackupPart.tracks: [song('t', 'L-old', 'a.mp3')],
    BackupPart.trackUser: [
      {'track': 't', 'lyrics_offset_ms': 0, 'excluded_at': 50},
    ],
  };

  test('a song restored here is never excluded by a file again', () async {
    final here = await folder('L-new');
    final id = TrackId(await track(here, 'a.mp3'));
    await scanned(here);
    final file = backup(excludedSong());
    await run(file);
    expect(await one('SELECT excluded_at FROM tracks'), 50);

    await MembershipRepository(db).restore([id]);
    // The mark is not a waiting line: not counted, and kept by a discard.
    expect(await pendingCount(db).getSingle(), 0);
    expect(await hasPending(db), isFalse);
    await dropPending(db);
    await run(file);

    expect(await one('SELECT excluded_at FROM tracks'), isNull);
  });

  test('a retry leaves a restored song in the Library too', () async {
    final here = await folder('L-new');
    await run(backup(excludedSong()));
    final id = TrackId(await track(here, 'a.mp3'));
    final membership = MembershipRepository(db);
    await membership.exclude([id], 60);
    await membership.restore([id]);

    await scanned(here);
    await retry();

    expect(await one('SELECT excluded_at FROM tracks'), isNull);
    expect(await hasPending(db), isFalse);
  });

  test('an exclusion taken back stays taken back', () async {
    final here = await folder('L-new');
    await track(here, 'ring/tone.mp3');
    await scanned(here);
    final file = backup({
      BackupPart.sources: [_folderSource],
      BackupPart.excludedFolders: [_folderLine('L-old', 'ring')],
    });
    await run(file);
    expect(await one('SELECT status FROM tracks'), 'hidden');

    await removeFolderExclusion(
      db,
      sourceId: here,
      folderKey: 'ring',
      now: 100,
    );
    await run(file);

    expect(
      await one(
        'SELECT count(*) FROM excluded_folders WHERE deleted_at IS NULL',
      ),
      0,
    );
    expect(await one('SELECT status FROM tracks'), isNot('hidden'));
  });

  Map<BackupPart, List<Row>> cloudFolder(String key) => {
    BackupPart.sources: [_davSource],
    BackupPart.cloudFolders: [_folderLine('W-old', key)],
  };

  Future<List<Row>> folders() => all(
    'SELECT folder_key FROM remote_library_folders WHERE deleted_at IS NULL',
  );

  test('an account with a folder here keeps that choice', () async {
    final dav = await account('W-new');
    await addRemoteLibraryFolder(db, dav, 'Nhac/Viet', 'Viet', 1);

    await run(backup(cloudFolder('')));

    expect(await folders(), [
      {'folder_key': 'Nhac/Viet'},
    ]);
  });

  test('cloud folders ask for no scan', () async {
    await account('W-new');
    await db.customStatement('UPDATE source_mounts SET last_scan_at = 1');

    await run(backup(cloudFolder('Nhac')));

    expect(await folders(), hasLength(1));
    expect(await all('SELECT scan_cursor, last_scan_at FROM source_mounts'), [
      {'scan_cursor': null, 'last_scan_at': 1},
    ]);
  });

  test('a folder of an account added later comes by itself', () async {
    await run(backup(cloudFolder('Nhac')));
    expect(await folders(), isEmpty);
    expect(await pendingCount(db).getSingle(), 0);

    await account('W-new');
    await retry();

    expect(await folders(), [
      {'folder_key': 'Nhac'},
    ]);
    expect(await one('SELECT count(*) FROM restore_pending'), 0);
  });

  test('without the settings only the cloud folders are left out', () async {
    await folder('L-new');
    final file = backup({
      BackupPart.sources: [_folderSource, _davSource],
      BackupPart.excludedFolders: [_folderLine('L-old', 'ring')],
      BackupPart.cloudFolders: [_folderLine('W-old', 'Nhac')],
    });
    // No account yet: nothing of its folders is kept for later.
    await run(file, cloudFolders: false);
    expect(await one('SELECT count(*) FROM restore_pending'), 0);

    await account('W-new');
    await run(file, cloudFolders: false);

    expect(await folders(), isEmpty);
    expect(await one('SELECT count(*) FROM excluded_folders'), 1);
  });

  test('a lost song of an excluded folder waits and comes hidden', () async {
    await run(
      backup({
        BackupPart.sources: [_folderSource],
        BackupPart.tracks: [
          song('t', 'L-old', 'ring/tone.mp3', {
            'status': 'missing',
            'missing_since': 5,
          }),
        ],
        BackupPart.plays: [play('h', 't')],
        BackupPart.excludedFolders: [_folderLine('L-old', 'ring')],
      }),
    );

    await scanned(await folder('L-new'));
    await retry();

    expect(await one('SELECT status FROM tracks'), 'hidden');
    expect(await one('SELECT count(*) FROM play_log'), 1);
  });

  const titles = 'SELECT title, album FROM tracks ORDER BY locator';

  test('edits of both sides are kept, and can be taken back', () async {
    final here = await folder('L-new');
    final a = await track(here, 'a.mp3');
    final b = await track(here, 'b.mp3');
    await scanned(here);
    await edit(db, a, set: {TrackEditField.title: 'Here'});

    const fields = {
      TrackEditField.title: 'There',
      TrackEditField.album: 'Their album',
    };
    await run(
      backup({
        BackupPart.sources: [
          _folderSource,
          source(_plugin, 'plugin', {'root': 'plug'}),
        ],
        BackupPart.tracks: [
          song('a', 'L-old', 'a.mp3'),
          song('b', 'L-old', 'b.mp3'),
          song('p', _plugin, 'p1', {
            'status': 'remote',
            'title': 'Plugin title',
            'album': 'Plugin album',
          }),
        ],
        // Only a song of the Library can be edited.
        BackupPart.libraryTracks: [inLibrary('p', 5)],
        BackupPart.trackEdits: [
          _editLine('a', fields),
          _editLine('b', fields),
          {
            ..._editLine('p', fields),
            'source_kind': 'plugin',
            'source': (encodeTrackSource(
              TrackSource(title: 'Plugin title', album: 'Plugin album'),
            ) as Ok<String, Object?>).value,
          },
        ],
      }),
    );

    expect(await all(titles), [
      {'title': 'Here', 'album': 'Their album'},
      {'title': 'There', 'album': 'Their album'},
      {'title': 'There', 'album': 'Their album'},
    ]);

    for (final id in [a, b, await idOf('p1')]) {
      await edit(db, id, unlock: {TrackEditField.title, TrackEditField.album});
    }
    expect(await all(titles), [
      {'title': 'T a.mp3', 'album': 'Alb'},
      {'title': 'T b.mp3', 'album': 'Alb'},
      {'title': 'Plugin title', 'album': 'Plugin album'},
    ]);
  });

  test('an edit of another version is counted and left out', () async {
    final here = await folder('L-new');
    await track(here, 'a.mp3');
    await scanned(here);

    final result = await run(
      backup({
        BackupPart.sources: [_folderSource],
        BackupPart.tracks: [song('a', 'L-old', 'a.mp3')],
        BackupPart.trackEdits: [
          _editLine('a', {TrackEditField.title: 'No'}, version: 99),
        ],
      }),
    );

    expect(result.invalid, 1);
    expect(await one('SELECT count(*) FROM track_edits'), 0);
    expect(await one('SELECT title FROM tracks'), 'T a.mp3');
  });

  test('two rejects that share a cut link leave one', () async {
    final here = await folder('L-new');
    await track(here, 'a.mp3');
    await scanned(here);
    Row reject(String hash) => {
      'track': 'a',
      'provider_id': 'prov',
      'remote_id': 'https://host.example.com',
      'content_hash': hash,
      'rejected_at': 1,
    };

    final result = await run(
      backup({
        BackupPart.sources: [_folderSource],
        BackupPart.tracks: [song('a', 'L-old', 'a.mp3')],
        BackupPart.lyricsRejects: [reject('one'), reject('two')],
      }),
    );

    expect(result.status, BackupImportStatus.done);
    expect(await one('SELECT count(*) FROM lyrics_rejects'), 1);
  });

  Future<int> found(String word) async => await one(
    'SELECT count(*) FROM track_search '
    "WHERE track_search MATCH '$word'",
  ) as int;

  test('a copy that was excluded leaves the one file here alone', () async {
    final old = openTestDb();
    addTearDown(old.close);
    final local = await folder('L-old', old);
    const size = {'size_bytes': 9};
    final kept = await track(local, 'A/x.mp3', size, old);
    final extra = TrackId(await track(local, 'B/x.mp3', size, old));
    await old.customStatement(
      'UPDATE tracks SET rating = 20, rating_updated_at = 100 WHERE id = ?',
      [kept],
    );
    await old.customStatement(
      'UPDATE tracks SET rating = 80, rating_updated_at = 200 WHERE id = ?',
      [extra.value],
    );
    await DbSongSpeedStore(
      old,
      now: () => DateTime.fromMillisecondsSinceEpoch(400),
    ).set(extra, 1.25);
    await setLyricsOff(old, extra, now: 500);
    await edit(old, extra.value, set: {TrackEditField.title: 'Extra'});
    await MembershipRepository(old).exclude([extra], 300);
    final file = await exported(old);

    Future<void> untouched() async {
      expect(await all('SELECT title, rating, excluded_at FROM tracks'), [
        {'title': 'T A/x.mp3', 'rating': 20, 'excluded_at': null},
      ]);
      for (final table in const [
        'song_speeds',
        'track_lyrics_choices',
        'track_edits',
      ]) {
        expect(await one('SELECT count(*) FROM $table'), 0);
      }
      expect(await pendingCount(db).getSingle(), greaterThan(0));
    }

    // Before the scan, then by the retry, then by the file again.
    await run(file);
    final here = await folder('L-new');
    await track(here, 'A/x.mp3', size);
    await scanned(here);
    await retry();
    await untouched();
    await retry();
    await run(file);
    await untouched();
  });

  /// A file whose one song is here under another name, edited on the old
  /// device.
  File renamed({Row more = const {}}) => backup({
    BackupPart.sources: [_folderSource],
    BackupPart.tracks: [
      song('a', 'L-old', 'old.mp3', {
        'title': 'Same',
        'artist': 'Ann',
        'album': 'Alb',
        'duration_ms': 3000,
        ...more,
      }),
    ],
    BackupPart.trackUser: [
      {
        'track': 'a',
        'rating': 80,
        'rating_updated_at': 100,
        'lyrics_offset_ms': 0,
      },
    ],
    BackupPart.trackEdits: [
      _editLine('a', {TrackEditField.title: 'New'}),
    ],
    BackupPart.plays: [play('h', 'a')],
  });

  Future<int> namedSame() async {
    final here = await folder('L-new');
    final id = await track(here, 'renamed.mp3', {
      'title': 'Same',
      'duration_ms': 3000,
    });
    await scanned(here);
    return id;
  }

  for (final status in const ['present', 'missing']) {
    test('a $status song renamed by an import is found again', () async {
      await namedSame();
      final file = renamed(
        more: {'status': status, if (status == 'missing') 'missing_since': 5},
      );
      expect((await run(file)).waiting, 0);
      expect(await one('SELECT title FROM tracks'), 'New');
      final before = await snapshot();

      final again = await run(file);

      expect(again.status, BackupImportStatus.nothingNew);
      expect(again.waiting, 0);
      expect(await snapshot(), before);
    });
  }

  test('history lost after a rename is written by the next import', () async {
    await namedSame();
    final file = renamed();
    await db.customStatement(
      'CREATE TRIGGER boom BEFORE INSERT ON play_log '
      "BEGIN SELECT RAISE(ABORT, 'boom'); END",
    );
    expect((await run(file)).status, BackupImportStatus.partial);
    expect(await one('SELECT title FROM tracks'), 'New');
    await db.customStatement('DROP TRIGGER boom');

    expect((await run(file)).status, BackupImportStatus.done);

    expect(await one('SELECT count(*) FROM play_log'), 1);
  });

  test('a song edited without its original names is not found', () async {
    final id = await namedSame();
    await upsertTrackEdit(
      db,
      trackUid: await one('SELECT uid FROM tracks WHERE id = $id') as String,
      edits: TrackEdits({TrackEditField.title: 'Same'}),
      sourceKind: 'file',
      now: 1,
    );

    expect((await run(renamed())).waiting, greaterThan(0));

    expect(await one('SELECT rating FROM tracks'), isNull);
  });

  test('a renamed album stays one album and keeps its cover', () async {
    final here = await folder('L-new');
    final ids = [
      await track(here, 'f/a.mp3'),
      await track(here, 'f/b.mp3', {'artist': 'Bob'}),
    ];
    await db.customStatement(
      "UPDATE track_artists SET artist_key = 'bob', artist_name = 'Bob' "
      'WHERE track_id = ?',
      [ids.last],
    );
    await scanned(here);
    // The keys and the grouping a scan gives.
    final rebuilder = TagTrackRebuilder(() => _rules);
    final stored = await readStoredTags(db, ids);
    await rebuilder.rebuild(db, [
      for (final tags in stored.values)
        TrackRebuild(
          stored: tags,
          base: rebuilder.capture(tags),
          edits: const TrackEdits.empty(),
        ),
    ], now: 1);
    await albumResolvePass(db);
    Future<Set<String>> albums() async => {
      for (final row in await all(
        'SELECT album_artist_key, album_title_key FROM tracks',
      ))
        AlbumKey(
          row['album_artist_key']! as String,
          row['album_title_key']! as String,
        ).encode(),
    };
    final before = (await albums()).single;
    await insertRow(db, 'custom_covers', {
      'kind': 'album',
      'item_key': before,
      'cover_key': 'ab/${'c' * 32}',
      'updated_at': 1,
    });

    await run(
      backup({
        BackupPart.sources: [_folderSource],
        BackupPart.tracks: [
          song('a', 'L-old', 'f/a.mp3'),
          song('b', 'L-old', 'f/b.mp3'),
        ],
        BackupPart.trackEdits: [
          for (final uid in const ['a', 'b'])
            _editLine(uid, {TrackEditField.album: 'Renamed'}),
        ],
      }),
    );

    final after = (await albums()).single;
    // Grouped again after the commit, in line with the scan's own passes.
    expect(regrouped, hasLength(1));
    expect(after, isNot(before));
    expect(await one('SELECT item_key FROM custom_covers'), after);
    expect(await found('renamed'), 2);
  });

  // Each call waits for its turn on the UI isolate while the import holds the
  // only connection.
  test('tag edits of more songs take no more calls to the database', () async {
    Future<int> calls(int songs) async {
      await db.close();
      final seen = _Calls();
      db = AppDatabase(
        NativeDatabase.memory(setup: configureConnection).interceptWith(seen),
      );
      final here = await folder('L-new');
      final plugin = await addSource(
        db,
        uid: _plugin,
        kind: 'plugin',
        root: 'plug',
      );
      for (var i = 0; i < songs; i++) {
        await track(here, 'f/$i.mp3');
        await track(plugin, 'f/p$i', {'status': 'remote'});
      }
      await scanned(here);
      final file = backup({
        BackupPart.sources: [
          _folderSource,
          source(_plugin, 'plugin', {'root': 'plug'}),
        ],
        BackupPart.tracks: [
          for (var i = 0; i < songs; i++) ...[
            song('a$i', 'L-old', 'f/$i.mp3'),
            song('p$i', _plugin, 'f/p$i', {'status': 'remote'}),
          ],
        ],
        BackupPart.trackEdits: [
          for (var i = 0; i < songs; i++)
            for (final uid in ['a$i', 'p$i'])
              _editLine(uid, {
                TrackEditField.title: 'New $i',
                TrackEditField.album: 'Mix',
                // Its key holds the folder, which the album pass adds.
                TrackEditField.albumArtist: 'Various Artists',
                TrackEditField.comment: 'Mine',
              }),
        ],
      });
      seen.count = 0;

      final result = await run(file);

      final count = seen.count;
      expect(result.counts.songSettings, songs * 2);
      expect(await one('SELECT count(*) FROM track_edits'), songs * 2);
      expect(
        await one(
          'SELECT count(*) FROM tracks AS t '
          'JOIN track_details AS d ON d.track_id = t.id '
          "WHERE t.title LIKE 'New %' AND d.comment = 'Mine' "
          'AND t.album_artist_key IS NOT t.album_base_artist_key',
        ),
        songs * 2,
      );
      return count;
    }

    expect(await calls(40), await calls(2));
  });

  test('the later time of the same value is kept', () async {
    final here = await folder('L-new');
    final id = TrackId(await track(here, 'a.mp3'));
    await scanned(here);
    await db.customStatement(
      'UPDATE tracks SET rating = 80, rating_updated_at = 100',
    );
    await DbSongSpeedStore(
      db,
      now: () => DateTime.fromMillisecondsSinceEpoch(100),
    ).set(id, 1.5);
    File of(int rating, int speed, int at) => backup({
      BackupPart.sources: [_folderSource],
      BackupPart.tracks: [song('a', 'L-old', 'a.mp3')],
      BackupPart.trackUser: [
        {
          'track': 'a',
          'rating': rating,
          'rating_updated_at': at,
          'lyrics_offset_ms': 0,
        },
      ],
      BackupPart.songSpeeds: [
        {'track': 'a', 'speed_pct': speed, 'updated_at': at},
      ],
    });

    await run(of(80, 150, 300));
    await run(of(20, 75, 200));

    expect(
      await all(
        'SELECT t.rating, s.speed_pct FROM tracks AS t '
        'JOIN song_speeds AS s ON s.track_id = t.id',
      ),
      [
        {'rating': 80, 'speed_pct': 150},
      ],
    );
  });

  test('a retry does not rewrite a line that still waits', () async {
    await run(
      backup({
        BackupPart.sources: [_folderSource],
        BackupPart.tracks: [
          song('a', 'L-old', 'a.mp3'),
          song('b', 'L-old', 'b.mp3'),
        ],
        BackupPart.songSpeeds: [
          for (final uid in const ['a', 'b'])
            {'track': uid, 'speed_pct': 75, 'updated_at': 1},
        ],
      }),
    );
    await scan(await folder('L-new'));
    await db.customStatement(
      'CREATE TRIGGER boom BEFORE UPDATE ON restore_pending '
      "WHEN old.part = 'song_speeds' "
      "BEGIN SELECT RAISE(ABORT, 'boom'); END",
    );

    await retry();

    expect(await one('SELECT count(*) FROM song_speeds'), 1);
    expect(await pendingCount(db).getSingle(), 1);
  });

  test('a retry excludes a folder after the cloud folder is added', () async {
    await run(
      backup({
        BackupPart.sources: [_davSource],
        BackupPart.excludedFolders: [_folderLine('W-old', 'Nhac/bo')],
        BackupPart.cloudFolders: [_folderLine('W-old', 'Nhac')],
      }),
    );
    final dav = await account('W-new');
    await track(dav, 'Nhac/bo/x.mp3', {
      'status': 'missing',
      'missing_since': 5,
    });

    await retry();

    expect(await one('SELECT status FROM tracks'), 'hidden');
    expect(await folders(), hasLength(1));
  });

  for (final (found, path, excludedAt) in const [
    ('name', 'B/x.mp3', null),
    ('path', 'A/x.mp3', 50),
  ]) {
    for (final retried in const [false, true]) {
      test('a song found by its $found keeps to the exclusion rule'
          '${retried ? ' on a retry' : ''}', () async {
        final file = backup({
          BackupPart.sources: [_folderSource],
          BackupPart.tracks: [
            song('t', 'L-old', 'A/x.mp3', {'size_bytes': 9}),
          ],
          BackupPart.trackUser: [
            {'track': 't', 'lyrics_offset_ms': 0, 'excluded_at': 50},
          ],
        });
        Future<void> addSong() async {
          final here = await folder('L-new');
          await track(here, path, {'size_bytes': 9});
          await scanned(here);
        }

        if (!retried) await addSong();
        final result = await run(file);
        if (retried) {
          await addSong();
          await retry();
        }

        expect(await one('SELECT excluded_at FROM tracks'), excludedAt);
        expect(result.invalid, 0);
        expect(await pendingCount(db).getSingle(), 0);
      });
    }
  }

  test('a file never has the lyrics of a song sent to an AI', () async {
    final here = await folder('L-new');
    final a = TrackId(await track(here, 'a.mp3'));
    await track(here, 'b.mp3');
    await scanned(here);
    await ReadingPrefsStore(db).setOverride(
      a,
      const TrackReadingOverride(source: ReadingSourceMode.onDeviceOnly),
      now: 100,
    );
    Row reading(String track, ReadingSourceMode source) => {
      'track': track,
      'enabled': 1,
      'source': source.name,
      'ai_plugin': 'ai',
      'updated_at': 500,
    };

    final result = await run(
      backup({
        BackupPart.sources: [_folderSource],
        BackupPart.tracks: [
          song('a', 'L-old', 'a.mp3'),
          song('b', 'L-old', 'b.mp3'),
          song('c', 'L-old', 'c.mp3'),
        ],
        BackupPart.trackReadingPrefs: [
          reading('a', ReadingSourceMode.aiPlugin),
          reading('b', ReadingSourceMode.auto),
          // Its song is not here.
          reading('c', ReadingSourceMode.aiPlugin),
        ],
      }),
    );

    expect((result.invalid, result.waiting), (0, 0));
    expect(await pendingCount(db).getSingle(), 0);
    expect(
      await all(
        'SELECT t.locator, p.source, p.ai_plugin FROM track_reading_prefs AS p '
        'JOIN tracks AS t ON t.id = p.track_id ORDER BY t.locator',
      ),
      [
        {'locator': 'a.mp3', 'source': 'onDeviceOnly', 'ai_plugin': null},
        {'locator': 'b.mp3', 'source': 'auto', 'ai_plugin': null},
      ],
    );
  });

  test('a file never switches on what is off for a song', () async {
    final here = await folder('L-new');
    const locators = ['a.mp3', 'b.mp3', 'c.mp3', 'd.mp3'];
    final ids = [
      for (final locator in locators) TrackId(await track(here, locator)),
    ];
    await scanned(here);
    final prefs = ReadingPrefsStore(db);
    for (final (id, mine) in [
      (
        ids[0],
        const TrackReadingOverride(source: ReadingSourceMode.onDeviceOnly),
      ),
      (ids[1], const TrackReadingOverride(enabled: false)),
      (ids[2], const TrackReadingOverride(style: 'off')),
    ]) {
      await prefs.setOverride(id, mine, now: 100);
    }
    await setLyricsOff(db, ids[3], now: 100);

    final result = await run(
      backup({
        BackupPart.sources: [_folderSource],
        BackupPart.tracks: [
          for (final locator in locators) song(locator, 'L-old', locator),
        ],
        BackupPart.trackReadingPrefs: [
          {'track': 'a.mp3', 'style': 'romajiOnly', 'updated_at': 500},
          {'track': 'b.mp3', 'enabled': 1, 'updated_at': 500},
          {'track': 'c.mp3', 'style': 'romajiOnly', 'updated_at': 500},
        ],
        BackupPart.trackLyricsChoices: [
          {'track': 'd.mp3', 'mode': 'file', 'updated_at': 500},
        ],
      }),
    );

    expect((result.invalid, result.waiting), (0, 0));
    expect(await pendingCount(db).getSingle(), 0);
    expect(
      await all(
        'SELECT p.enabled, p.style, p.source FROM track_reading_prefs AS p '
        'JOIN tracks AS t ON t.id = p.track_id ORDER BY t.locator',
      ),
      [
        {'enabled': null, 'style': 'romajiOnly', 'source': 'onDeviceOnly'},
        {'enabled': 0, 'style': null, 'source': null},
        {'enabled': null, 'style': 'off', 'source': null},
      ],
    );
    expect(await all('SELECT mode, updated_at FROM track_lyrics_choices'), [
      {'mode': 'off', 'updated_at': 100},
    ]);
  });

  for (final retried in const [false, true]) {
    test('an AI song style of a language off here is not taken'
        '${retried ? ' on a retry' : ''}', () async {
      await settings.write('lyrics.reading.ja_style', 'off');
      await settings.write('lyrics.reading.source', 'aiPlugin');
      Future<void> addSongs() async {
        final here = await folder('L-new');
        await track(here, 'a.mp3');
        await track(here, 'b.mp3');
        final shown = TrackId(await track(here, 'c.mp3'));
        await scanned(here);
        await ReadingPrefsStore(db).setOverride(
          shown,
          const TrackReadingOverride(style: 'furiganaOnly'),
          now: 100,
        );
      }

      final file = backup({
        BackupPart.sources: [_folderSource],
        BackupPart.tracks: [
          for (final uid in const ['a', 'b', 'c'])
            song(uid, 'L-old', '$uid.mp3'),
        ],
        BackupPart.trackReadingPrefs: [
          for (final (uid, style) in const [
            ('a', 'romajiOnly'),
            ('b', 'pinyinUnder'),
            ('c', 'romajiOnly'),
          ])
            {'track': uid, 'style': style, 'updated_at': 500},
        ],
      });
      if (!retried) await addSongs();
      await run(file);
      if (retried) {
        await addSongs();
        await retry();
      }

      expect(
        await all(
          'SELECT t.locator, p.style FROM track_reading_prefs AS p '
          'JOIN tracks AS t ON t.id = p.track_id ORDER BY t.locator',
        ),
        [
          {'locator': 'b.mp3', 'style': 'pinyinUnder'},
          {'locator': 'c.mp3', 'style': 'romajiOnly'},
        ],
      );
      expect(await pendingCount(db).getSingle(), 0);
    });
  }

  test(
    'a song style waits out a language the same file switched off',
    () async {
      await run(
        backup({
          BackupPart.sources: [_folderSource],
          BackupPart.tracks: [song('a', 'L-old', 'a.mp3')],
          BackupPart.trackReadingPrefs: [
            {
              'track': 'a',
              'enabled': 1,
              'style': 'romajiOnly',
              'updated_at': 500,
            },
          ],
        }),
      );
      // The settings of the file are written after its library.
      await settings.write('lyrics.reading.ja_style', 'off');
      final here = await folder('L-new');
      await track(here, 'a.mp3');
      await scanned(here);
      await retry();

      expect(await all('SELECT enabled, style FROM track_reading_prefs'), [
        {'enabled': 1, 'style': 'romajiOnly'},
      ]);
      expect(await pendingCount(db).getSingle(), 0);
    },
  );
}

/// How often the database is called; a batch is one call.
class _Calls extends QueryInterceptor {
  int count = 0;

  @override
  Future<void> runBatched(
    QueryExecutor executor,
    BatchedStatements statements,
  ) {
    count++;
    return super.runBatched(executor, statements);
  }

  @override
  Future<void> runCustom(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    count++;
    return super.runCustom(executor, statement, args);
  }

  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    count++;
    return super.runInsert(executor, statement, args);
  }

  @override
  Future<int> runUpdate(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    count++;
    return super.runUpdate(executor, statement, args);
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    count++;
    return super.runSelect(executor, statement, args);
  }
}
