import 'dart:convert';

import 'package:drift/drift.dart'
    show
        ApplyInterceptor,
        OrderingTerm,
        QueryExecutor,
        QueryInterceptor,
        TransactionExecutor,
        Value,
        Variable,
        driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart' hide TrackEdits;
import 'package:hilody/src/database/remote_library_folders.dart';
import 'package:hilody/src/library/data/cloud/listing_runner.dart';
import 'package:hilody/src/library/data/cloud/scan_state_reader_impl.dart';
import 'package:hilody/src/library/data/edits/track_edits_store.dart';
import 'package:hilody/src/library/data/favorites_repository.dart';
import 'package:hilody/src/library/data/scan/album_resolve_pass.dart';
import 'package:hilody/src/library/data/scan/track_gc_runner.dart';
import 'package:hilody/src/library/domain/cloud/cloud_versions.dart';
import 'package:hilody/src/library/domain/cloud/move_match.dart';
import 'package:hilody/src/library/domain/tags/track_edits.dart';
import 'package:hilody/src/library/domain/cloud/paged_listing.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/testing.dart';
import 'package:logging/logging.dart';

import 'fixture.dart';

class Pages extends FakeScanProvider {
  Pages()
    : super(
        files: {},
        probes: {'a': const ScanProbe(caps: caps)},
      );
  @override
  Stream<ScanBatch> listAll(
    LibraryFolders scope, {
    ScanCursor? resume,
    required ScanStateReader state,
    required CancelToken cancel,
  }) async* {
    for (var i = 1; i <= 2; i++) {
      yield ScanBatch(
        entries: [RemoteEntry(locator: 'a/$i', name: '$i')],
        nodes: [ScanNode(key: 'a', gen: i)],
        cursor: ScanCursor(
          caps: caps,
          folders: {'a': FolderCursor(gen: i, fullAt: DateTime.utc(2026))},
        ),
      );
    }
  }
}

class EtagListing extends FakeScanProvider {
  EtagListing()
    : super(
        files: {},
        probes: {
          for (final key in ['a', 'b']) key: const ScanProbe(caps: caps),
        },
      );
  bool first = true;
  @override
  Stream<ScanBatch> listAll(
    LibraryFolders scope, {
    ScanCursor? resume,
    required ScanStateReader state,
    required CancelToken cancel,
  }) async* {
    const old = ScanNode(key: 'a/sub', gen: 1, etag: 'old');
    const next = ScanNode(key: 'b', gen: 1, etag: 'next');
    if ((await state.readNode(old.key))?.etag != old.etag) {
      yield ScanBatch(
        entries: const [],
        nodes: const [old],
        completeScope: first ? null : LibraryFolders(['a']),
      );
    }
    first = false;
    if ((await state.readNode(next.key))?.etag != next.etag) {
      yield ScanBatch(
        entries: const [
          RemoteEntry(locator: 'b/new.mp3', name: 'new', fileId: '1'),
        ],
        nodes: const [next],
        completeScope: LibraryFolders(['b']),
      );
    }
  }
}

class Calls extends FakeScanProvider {
  Calls(Fixture f) : super(files: f.files, probes: f.probes);
  final calls = <Object>[];
  @override
  void beginScan(ScanCapabilities? stored, {required bool full}) =>
      calls.addAll([?stored?.toJson(), full]);
  @override
  Future<Result<ScanProbe, SourceError>> probe(
    String folderKey, {
    required CancelToken cancel,
  }) {
    calls.add('probe');
    return super.probe(folderKey, cancel: cancel);
  }
}

void main() {
  late Fixture f;
  late String uid;
  late ListingRunner runner;
  const song = RemoteEntry(locator: 'a/song.mp3', name: 'song', fileId: '1');
  const b = RemoteEntry(locator: 'b/two.mp3', name: 'two', fileId: '2');
  Future<List<Track>> tracks() => f.db.select(f.db.tracks).get();
  setUp(() async {
    f = Fixture();
    addTearDown(f.db.close);
    uid = await f.add();
    runner = ListingRunner(f.db, f);
    f.probes.addAll({
      'a': const ScanProbe(caps: caps),
      'b': const ScanProbe(caps: caps),
    });
    f.files.addAll({
      'a': [song],
      'b': [b],
    });
  });
  test('a run starts the scan once, with the stored caps', () async {
    await f.repo.addLibraryFolder(uid, 'a');
    await runner.run(uid, CancelToken());
    for (final full in [false, true]) {
      final provider = Calls(f);
      await ListingRunner(f.db, provider).run(uid, CancelToken(), full: full);
      expect(provider.calls.take(2), [caps.toJson(), full]);
      expect(provider.calls.skip(2), isNotEmpty);
      expect(provider.calls.skip(2), everyElement('probe'));
    }
  });
  group('without a move key', () {
    const noKey = ScanCapabilities(
      listingMode: ListingMode.propfindDepth1,
      changeSignal: ChangeSignal.none,
      moveKey: MoveKey.none,
      childCounts: false,
      gzip: false,
      rangeReads: true,
    );
    RemoteEntry file(String path, [int? size = 12]) =>
        RemoteEntry(locator: path, name: 'same display name', size: size);
    final old = file('a/song.mp3');
    final dest = file('b/song.mp3');
    setUp(() async {
      for (final key in ['a', 'b']) {
        await f.repo.addLibraryFolder(uid, key);
        f.probes[key] = const ScanProbe(caps: noKey);
      }
      f.files['a'] = [old];
      f.files['b'] = [];
    });

    Future<Track> prepareMove() async {
      await runner.run(uid, CancelToken());
      f.files['a'] = [];
      f.files['b'] = [dest];
      return (await tracks()).single;
    }

    test('a unique move keeps the favorite and uid', () async {
      final original = await prepareMove();
      final favorites = FavoritesRepository(f.db);
      await favorites.setFavorite([TrackId(original.id)], true);
      await runner.run(uid, CancelToken());
      final moved = (await tracks()).single;
      expect(moved.locator, dest.locator);
      expect(moved.id, original.id);
      expect(moved.uid, original.uid);
      expect(await favorites.watchIds().first, contains(TrackId(moved.id)));
    });

    test(
      'a previously missing song can move into a separately scanned root',
      () async {
        final original = await prepareMove();
        await runner.run(uid, CancelToken(), keys: {'a'});
        expect((await tracks()).single.status, 'missing');
        await runner.run(uid, CancelToken(), keys: {'b'});
        final moved = (await tracks()).single;
        expect(moved.id, original.id);
        expect(moved.locator, dest.locator);
        expect(moved.status, 'present');
      },
    );

    test('a stationary copy does not compete with a move', () async {
      final copy = file('b/copy/song.mp3');
      f.files['b'] = [copy];
      await runner.run(uid, CancelToken());
      final original = (await tracks()).singleWhere(
        (t) => t.locator == old.locator,
      );
      f.files['a'] = [];
      f.files['b'] = [dest, copy];
      await runner.run(uid, CancelToken());
      expect(
        (await tracks()).singleWhere((t) => t.id == original.id).locator,
        dest.locator,
      );
    });

    for (final (reason, next) in [
      ('a case-only rename', file('b/Song.mp3')),
      ('a size change', file(dest.locator, 13)),
    ]) {
      test('$reason creates a new song', () async {
        final original = await prepareMove();
        f.files['b'] = [next];
        await runner.run(uid, CancelToken());
        final rows = await tracks();
        expect(rows.singleWhere((t) => t.id == original.id).status, 'missing');
        final added = rows.singleWhere((t) => t.locator == next.locator);
        expect(added.id, isNot(original.id));
        expect(added.status, 'present');
      });
    }

    test('two disappearing files are ambiguous', () async {
      f.files['a'] = [old, file('a/copy/song.mp3')];
      await runner.run(uid, CancelToken());
      f.files['a'] = [];
      f.files['b'] = [dest];
      await runner.run(uid, CancelToken());
      final rows = await tracks();
      expect(rows.where((t) => t.status == 'missing'), hasLength(2));
      expect(
        rows.singleWhere((t) => t.status == 'present').locator,
        dest.locator,
      );
    });

    test('two new paths are ambiguous', () async {
      final original = await prepareMove();
      f.files['a'] = [file('a/copy/song.mp3')];
      await runner.run(uid, CancelToken());
      final rows = await tracks();
      expect(rows.singleWhere((t) => t.id == original.id).status, 'missing');
      expect(rows.where((t) => t.status == 'present'), hasLength(2));
    });

    test('an incremental move waits for a complete listing', () async {
      final original = await prepareMove();
      final cursor = ScanCursor(
        caps: noKey,
        folders: {
          for (final key in ['a', 'b'])
            key: FolderCursor(gen: 1, fullAt: DateTime.utc(2026)),
        },
      );
      await f.db.customStatement('UPDATE source_mounts SET scan_cursor=?', [
        jsonEncode(cursor.toJson()),
      ]);
      final incremental = ListingRunner(
        f.db,
        FakeScanProvider(files: f.files, changes: f.files, probes: f.probes),
      );
      expect(await incremental.run(uid, CancelToken()), 0);
      expect((await tracks()).single.locator, old.locator);
      expect(
        readCursor(
          (await f.repo.accounts.live(uid)).mount.scanCursor,
          LibraryFolders(['a', 'b']),
        )!.folders,
        isEmpty,
      );
      await incremental.run(uid, CancelToken());
      final moved = (await tracks()).single;
      expect(moved.id, original.id);
      expect(moved.locator, dest.locator);
    });
  });
  test(
    'unchanged root is skipped while its sibling updates and keeps checkpoints',
    () async {
      await f.repo.addLibraryFolder(uid, 'a');
      await f.repo.addLibraryFolder(uid, 'b');
      final stored = ScanCursor(
        caps: caps,
        folders: {
          'a': FolderCursor(
            rootEtag: 'same',
            gen: 1,
            fullAt: DateTime.utc(2026),
          ),
          'b': FolderCursor(
            rootEtag: 'before',
            gen: 2,
            fullAt: DateTime.utc(2026),
          ),
        },
      );
      await f.db.customStatement('UPDATE source_mounts SET scan_cursor=?', [
        jsonEncode(stored.toJson()),
      ]);
      f.probes['a'] = const ScanProbe(caps: caps, rootEtag: 'same');
      f.probes['b'] = const ScanProbe(caps: caps, rootEtag: 'after');
      await runner.run(uid, CancelToken());
      expect((await tracks()).single.locator, b.locator);
      final saved = readCursor(
        (await f.repo.accounts.live(uid)).mount.scanCursor,
        LibraryFolders(['a', 'b']),
      );
      expect(saved!.folders['a']!.gen, 1);
      await runner.run(uid, CancelToken(), full: true, keys: {'a'});
      expect(
        (await tracks()).map((t) => t.locator),
        unorderedEquals([b.locator, song.locator]),
      );
      await f.db.customStatement('UPDATE source_mounts SET scan_cursor=?', [
        '{"v":0}',
      ]);
      f.files['a'] = [];
      await runner.run(uid, CancelToken());
      expect(
        (await tracks()).firstWhere((t) => t.locator == song.locator).status,
        'missing',
      );
    },
  );
  test('out-of-scope entries fail without committing a partial page', () async {
    await f.repo.addLibraryFolder(uid, 'a');
    f.files['a'] = [song, b];
    await expectLater(
      runner.run(uid, CancelToken()),
      throwsA(isA<SourceError>()),
    );
    expect(await tracks(), isEmpty);
  });
  test('an incomplete full traversal cannot authorize a later skip', () async {
    await f.repo.addLibraryFolder(uid, 'a');
    await ListingRunner(f.db, Pages()).run(uid, CancelToken(), full: true);
    final saved = readCursor(
      (await f.repo.accounts.live(uid)).mount.scanCursor,
      LibraryFolders(['a']),
    );
    expect(saved!.folders, isEmpty);
    expect((await tracks()).length, 2);
  });
  test('no roots make no requests and unchanged second scan issues no track writes', () async {
    await runner.run(uid, CancelToken());
    expect(f.checks, 0);
    await f.repo.addLibraryFolder(uid, 'a');
    await runner.run(uid, CancelToken());
    expect((await tracks()).single.locator, song.locator);
    for (final op in ['UPDATE', 'INSERT', 'DELETE']) {
      await f.db.customStatement(
        "CREATE TRIGGER guard_$op BEFORE $op ON tracks BEGIN SELECT RAISE(ABORT,'unexpected write'); END",
      );
    }
    expect(await runner.run(uid, CancelToken()), 0);
  });
  test(
    'incomplete and capped pages never mark missing, completed roots do',
    () async {
      await f.repo.addLibraryFolder(uid, 'a');
      await f.repo.addLibraryFolder(uid, 'b');
      await runner.run(uid, CancelToken());
      await expectLater(
        ListingRunner(f.db, f, maxEntries: 1).run(uid, CancelToken()),
        throwsA(isA<SourceError>()),
      );
      expect((await tracks()).map((t) => t.status), everyElement('present'));
      final partial = FakeScanProvider(
        files: {'a': [], 'b': []},
        incomplete: {'b'},
        probes: f.probes,
      );
      await ListingRunner(f.db, partial).run(uid, CancelToken());
      expect(
        {for (final t in await tracks()) t.locator: t.status},
        {song.locator: 'missing', b.locator: 'present'},
      );
    },
  );
  test(
    'held moves invalidate saved and incoming etags on both sides',
    () async {
      for (final key in ['a', 'b']) {
        await f.repo.addLibraryFolder(uid, key);
      }
      f.files['a'] = [
        const RemoteEntry(locator: 'a/sub/song.mp3', name: 'song', fileId: '1'),
      ];
      f.files['b'] = [];
      await runner.run(uid, CancelToken());
      final original = (await tracks()).single;
      final listing = ListingRunner(f.db, EtagListing());
      expect(await listing.run(uid, CancelToken(), full: true), 0);
      await listing.run(uid, CancelToken());
      final moved = (await tracks()).single;
      expect(moved.id, original.id);
      expect(moved.locator, 'b/new.mp3');
    },
  );
  test(
    'second incomplete move pass inserts the new file and ends the hold',
    () async {
      for (final key in ['a', 'b']) {
        await f.repo.addLibraryFolder(uid, key);
      }
      f.files['b'] = [];
      await runner.run(uid, CancelToken());
      f.files['a'] = [];
      f.files['b'] = [
        const RemoteEntry(locator: 'b/new.mp3', name: 'new', fileId: '1'),
      ];
      final provider = FakeScanProvider(
        files: f.files,
        incomplete: {'a'},
        probes: f.probes,
      );
      expect(
        await ListingRunner(f.db, provider).run(uid, CancelToken(), full: true),
        0,
      );
      expect((await tracks()).single.locator, song.locator);
      final logs = <LogRecord>[];
      final sub = Logger.root.onRecord.listen(logs.add);
      addTearDown(sub.cancel);
      expect(await ListingRunner(f.db, provider).run(uid, CancelToken()), 1);
      expect(
        logs.where(
          (r) =>
              r.level == Level.INFO &&
              r.message.contains('Move unconfirmed after two scans'),
        ),
        hasLength(1),
      );
      expect(
        {for (final t in await tracks()) t.locator: t.status},
        {song.locator: 'present', 'b/new.mp3': 'present'},
      );
      expect(await ListingRunner(f.db, provider).run(uid, CancelToken()), 0);
    },
  );
  test('a rename keeps the albums of one name split', () async {
    await f.repo.addLibraryFolder(uid, 'a');
    f.files['a'] = [
      const RemoteEntry(locator: 'a/x.mp3', name: 'x', fileId: '1'),
      const RemoteEntry(locator: 'a/y.mp3', name: 'y', fileId: '2'),
    ];
    await runner.run(uid, CancelToken());
    final x = (await tracks()).firstWhere((t) => t.locator == 'a/x.mp3');
    await f.db.customStatement(
      "UPDATE tracks SET album_artist = 'A', album_artist_key = 'a', "
      "album_base_artist_key = 'a', album_base_title_key = 'al', "
      "album_title_key = 'al', album = 'Al', "
      "mb_album_id = CASE id WHEN ${x.id} THEN 'm1' ELSE 'm2' END",
    );
    await upsertTrackEdit(
      f.db,
      trackUid: x.uid,
      edits: TrackEdits(const {TrackEditField.album: 'Al'}, albumId: 'm1'),
      source: TrackSource(
        albumArtists: const ['A'],
        album: 'Other',
        mbAlbumId: 'm2',
      ),
      sourceKind: TrackEditSourceKind.file,
      now: 1,
    );
    await albumResolvePass(f.db);
    Future<List<String?>> keys() async => [
      for (final t in await (f.db.select(
        f.db.tracks,
      )..orderBy([(t) => OrderingTerm(expression: t.id)])).get())
        t.albumTitleKey,
    ];
    final split = await keys();
    expect(split.toSet(), {
      'al${albumKeySeparator}mm1',
      'al${albumKeySeparator}mm2',
    });

    f.files['a'] = [
      const RemoteEntry(locator: 'a/z.mp3', name: 'z', fileId: '1'),
      const RemoteEntry(locator: 'a/y.mp3', name: 'y', fileId: '2'),
    ];
    await ListingRunner(
      f.db,
      f,
      runLibraryPasses: (titles) =>
          albumResolvePass(f.db, baseTitleKeys: titles),
    ).run(uid, CancelToken(), full: true);
    expect((await tracks()).map((t) => t.locator), contains('a/z.mp3'));
    expect(await keys(), split);
  });
  test('renaming a track at constant revision rebuilds name key and filename title while keeping tagged titles', () async {
    for (final key in ['a', 'b']) {
      await f.repo.addLibraryFolder(uid, key);
    }
    f.files['a'] = [
      const RemoteEntry(
        locator: 'a/untagged.mp3',
        name: 'untagged',
        fileId: '1',
      ),
      const RemoteEntry(locator: 'a/tagged.mp3', name: 'tagged', fileId: '2'),
      const RemoteEntry(
        locator: 'a/enriched_stem.mp3',
        name: 'enriched_stem',
        fileId: '3',
      ),
    ];
    f.files['b'] = [];
    await runner.run(uid, CancelToken());
    final before = {for (final t in await tracks()) t.locator: t};
    await f.db.customStatement(
      'UPDATE tracks SET title=?, title_sort=?, title_search=?, tags_version=? WHERE id=?',
      [
        'Real Tag Title',
        sortForm('Real Tag Title'),
        searchForm('Real Tag Title'),
        cloudTagsVersion,
        before['a/tagged.mp3']!.id,
      ],
    );
    await f.db.customStatement('UPDATE tracks SET tags_version=? WHERE id=?', [
      cloudTagsVersion,
      before['a/enriched_stem.mp3']!.id,
    ]);

    f.files['a'] = [];
    f.files['b'] = [
      const RemoteEntry(
        locator: 'b/new_untagged.mp3',
        name: 'new_untagged',
        fileId: '1',
      ),
      const RemoteEntry(
        locator: 'b/new_tagged.mp3',
        name: 'new_tagged',
        fileId: '2',
      ),
      const RemoteEntry(
        locator: 'b/new_stem.mp3',
        name: 'new_stem',
        fileId: '3',
      ),
    ];
    await runner.run(uid, CancelToken());

    final after = {for (final t in await tracks()) t.id: t};
    final untagged = after[before['a/untagged.mp3']!.id]!;
    expect(untagged.locator, 'b/new_untagged.mp3');
    expect(untagged.nameKey, groupKey('new_untagged'));
    expect(untagged.title, 'new_untagged');
    expect(untagged.titleSort, sortForm('new_untagged'));
    expect(untagged.titleSearch, searchForm('new_untagged'));
    expect(untagged.songKey, songKey(title: 'new_untagged', artists: const []));
    expect(untagged.tagsVersion, 0);

    final tagged = after[before['a/tagged.mp3']!.id]!;
    expect(tagged.locator, 'b/new_tagged.mp3');
    expect(tagged.nameKey, groupKey('new_tagged'));
    expect(tagged.title, 'Real Tag Title');
    expect(tagged.tagsVersion, cloudTagsVersion);

    final enrichedStem = after[before['a/enriched_stem.mp3']!.id]!;
    expect(enrichedStem.locator, 'b/new_stem.mp3');
    expect(enrichedStem.nameKey, groupKey('new_stem'));
    expect(enrichedStem.title, 'new_stem');
    expect(enrichedStem.tagsVersion, 0);
  });
  test(
    'reusing a moved path keeps playlist and history with the moved track',
    () async {
      for (final key in ['a', 'b']) {
        await f.repo.addLibraryFolder(uid, key);
      }
      f.files['b'] = [];
      await runner.run(uid, CancelToken());
      final original = (await tracks()).single;
      final playlist = await f.db.customInsert(
        "INSERT INTO playlists(uid,name,created_at,updated_at) VALUES('list','List',1,1)",
      );
      await f.db.customStatement(
        "INSERT INTO playlist_entries(uid,playlist_id,track_id,sort_key,added_at,updated_at) VALUES('entry',?,?,'a',1,1)",
        [playlist, original.id],
      );
      await f.db.customStatement(
        "INSERT INTO play_log(uid,track_id,played_at,device_id,updated_at) VALUES('play',?,1,'device',1)",
        [original.id],
      );
      f.files['a'] = [];
      f.files['b'] = [
        const RemoteEntry(locator: 'b/song.mp3', name: 'song', fileId: '1'),
      ];
      await runner.run(uid, CancelToken(), full: true);
      f.files['a'] = [
        const RemoteEntry(locator: 'a/song.mp3', name: 'new', fileId: '2'),
      ];
      await runner.run(uid, CancelToken(), full: true);
      final rows = await tracks();
      expect(rows, hasLength(2));
      expect(rows.map((t) => t.status), everyElement('present'));
      final moved = rows.singleWhere((t) => t.locator == 'b/song.mp3');
      expect(moved.id, original.id);
      expect(moved.uid, original.uid);
      for (final table in ['playlist_entries', 'play_log']) {
        final link = await f.db
            .customSelect(
              'SELECT track_id FROM $table WHERE deleted_at IS NULL',
            )
            .getSingle();
        expect(link.read<int>('track_id'), moved.id);
      }
      expect(
        rows.singleWhere((t) => t.locator == song.locator).uid,
        isNot(original.uid),
      );
    },
  );
  test(
    'incremental move defers both checkpoints and preserves saved identity',
    () async {
      for (final key in ['a', 'b']) {
        await f.repo.addLibraryFolder(uid, key);
      }
      f.files['b'] = [];
      await runner.run(uid, CancelToken());
      final original = (await tracks()).single;
      await f.db.customStatement('UPDATE tracks SET in_library=1');
      final cursor = ScanCursor(
        caps: caps,
        folders: {
          for (final key in ['a', 'b'])
            key: FolderCursor(gen: 1, fullAt: DateTime.now().toUtc()),
        },
      );
      await f.db.customStatement('UPDATE source_mounts SET scan_cursor=?', [
        jsonEncode(cursor.toJson()),
      ]);
      f.files['a'] = [];
      f.files['b'] = [
        const RemoteEntry(locator: 'b/new.mp3', name: 'new', fileId: '1'),
      ];
      final incremental = ListingRunner(
        f.db,
        FakeScanProvider(files: f.files, changes: f.files, probes: f.probes),
      );
      expect(await incremental.run(uid, CancelToken()), 0);
      expect((await tracks()).single.locator, song.locator);
      expect(
        readCursor(
          (await f.repo.accounts.live(uid)).mount.scanCursor,
          LibraryFolders(['a', 'b']),
        )!.folders,
        isEmpty,
      );
      await incremental.run(uid, CancelToken());
      final moved = (await tracks()).single;
      expect(moved.id, original.id);
      expect(moved.locator, 'b/new.mp3');
      expect(moved.inLibrary, 1);
      expect(moved.lib, 1);
    },
  );
  test(
    'restoring an excluded file writes correct membership immediately',
    () async {
      await f.repo.addLibraryFolder(uid, 'a');
      await runner.run(uid, CancelToken());
      await f.db.customStatement(
        "UPDATE tracks SET excluded_at=1,missing_since=1,status='missing'",
      );
      await f.db.customStatement(
        "CREATE TRIGGER guard_restore BEFORE UPDATE OF status ON tracks WHEN NEW.status='present' AND NEW.lib<>0 BEGIN SELECT RAISE(ABORT,'excluded file'); END",
      );
      await runner.run(uid, CancelToken());
      expect((await tracks()).single.status, 'present');
      expect((await tracks()).single.lib, 0);
    },
  );
  test('one-to-one move across folders preserves saved identity', () async {
    await f.repo.addLibraryFolder(uid, 'a');
    await f.repo.addLibraryFolder(uid, 'b');
    await runner.run(uid, CancelToken());
    final original = (await tracks()).firstWhere(
      (t) => t.locator == song.locator,
    );
    await f.db.customStatement('UPDATE tracks SET in_library=1 WHERE id=?', [
      original.id,
    ]);
    f.files['a'] = [];
    f.files['b'] = [
      b,
      const RemoteEntry(locator: 'b/new.mp3', name: 'new', fileId: '1'),
    ];
    await runner.run(uid, CancelToken());
    final moved = (await tracks()).firstWhere((t) => t.id == original.id);
    expect(moved.uid, original.uid);
    expect(moved.locator, 'b/new.mp3');
    expect(moved.inLibrary, 1);
    expect((await tracks()).length, 2);
  });
  test(
    'held and ordinary tracks restore after folder and source removal',
    () async {
      await f.repo.addLibraryFolder(uid, 'a');
      await f.repo.addLibraryFolder(uid, 'b');
      await runner.run(uid, CancelToken());
      final held = (await tracks()).firstWhere(
        (t) => t.locator.startsWith('a/'),
      );
      await FavoritesRepository(f.db).setFavorite([TrackId(held.id)], true);
      await f.repo.removeLibraryFolder(uid, 'a');
      await f.repo.removeLibraryFolder(uid, 'b');
      expect(
        (await tracks()).map((t) => t.status),
        unorderedEquals(['remote', 'hidden']),
      );
      await f.repo.addLibraryFolder(uid, 'a');
      await f.repo.addLibraryFolder(uid, 'b');
      await runner.run(uid, CancelToken());
      expect((await tracks()).map((t) => t.status), ['present', 'present']);
      await f.repo.remove(uid);
      expect(
        (await tracks()).map((t) => t.status),
        unorderedEquals(['remote', 'hidden']),
      );
      expect(await f.add(), uid);
      await runner.run(uid, CancelToken());
      expect((await tracks()).map((t) => t.status), ['present', 'present']);
    },
  );
  test('cancellation preserves only committed node and cursor and forces full retry', () async {
    await f.repo.addLibraryFolder(uid, 'a');
    final token = CancelToken();
    await expectLater(
      ListingRunner(
        f.db,
        Pages(),
      ).run(uid, token, progress: (_, _) => token.cancel()),
      throwsA(isA<SourceError>()),
    );
    final row = await f.repo.accounts.live(uid);
    expect((await tracks()).single.locator, 'a/1');
    expect(
      (await ScanStateReaderImpl(f.db, row.source.id).readNode('a'))!.gen,
      1,
    );
    final raw = row.mount.scanCursor!;
    expect(
      ScanCursor.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
        scope: LibraryFolders(['a']),
      ).folders['a']!.gen,
      1,
    );
    expect(readCursor(raw, LibraryFolders(['a']))!.folders, isEmpty);
    expect(readCursor('{"v":1}', LibraryFolders(['a'])), isNull);
  });
  test('ambiguous and incomplete move keys are discarded', () {
    final index = MoveIndex<int>()
      ..add('key', 1)
      ..add('key', 2);
    expect(index.unique('key'), isNull);
    expect(
      moveSignal(MoveKey.sizeEtag, '[null,12,"abc",null]', song.locator),
      '[12,"abc"]',
    );
    expect(
      moveSignal(MoveKey.sizeEtag, '[null,null,"abc",null]', song.locator),
      isNull,
    );
  });
  test(
    'missing folder probe preserves its songs and reconciles its sibling',
    () async {
      for (final key in ['a', 'b']) {
        await f.repo.addLibraryFolder(uid, key);
      }
      await runner.run(uid, CancelToken());
      final provider = MissingFolder();
      expect(
        await ListingRunner(f.db, provider).run(uid, CancelToken(), full: true),
        1,
      );
      expect(
        {for (final t in await tracks()) t.locator: t.status},
        {song.locator: 'present', b.locator: 'missing', 'b/new.mp3': 'present'},
      );
    },
  );
  for (final status in [429, 503, 401]) {
    test('propagates probe failure $status without starting listing', () async {
      await f.repo.addLibraryFolder(uid, 'a');
      await expectLater(
        ListingRunner(f.db, Rejected(status)).run(uid, CancelToken()),
        throwsA(
          isA<SourceError>().having(
            (e) => e.kind,
            'kind',
            status == 401
                ? SourceErrorKind.authFailed
                : SourceErrorKind.rateLimited,
          ),
        ),
      );
      expect(await tracks(), isEmpty);
    });
  }
  test('policy-excluded saved rows are separated before move matching and become remote', () async {
    await f.repo.addLibraryFolder(uid, 'a');
    final source = await (f.db.select(
      f.db.sources,
    )..where((s) => s.uid.equals(uid))).getSingle();
    final excludedId = await f.db.customInsert(
      "INSERT INTO tracks(uid,source_id,locator,rel_path,title,status,in_library,lib,revision,size_bytes,added_at,updated_at) "
      "VALUES('excl-uid',?,'a/@Recycle/song.mp3','a/@Recycle/song.mp3','Old','present',1,1,'[\"1\",12,null,null]',12,1,1)",
      variables: [Variable(source.id)],
    );
    f.files['a'] = [
      const RemoteEntry(
        locator: 'a/song.mp3',
        name: 'song.mp3',
        size: 12,
        fileId: '1',
      ),
    ];
    await runner.run(uid, CancelToken());
    final byLocator = {for (final t in await tracks()) t.locator: t};
    expect(
      byLocator.keys,
      unorderedEquals(['a/@Recycle/song.mp3', 'a/song.mp3']),
    );
    final retired = byLocator['a/@Recycle/song.mp3']!;
    expect(retired.id, excludedId);
    expect(retired.status, TrackStatus.remote);
    expect(retired.inLibrary, 1);
    expect(retired.lib, 1);
    final fresh = byLocator['a/song.mp3']!;
    expect(fresh.id, isNot(excludedId));
    expect(fresh.status, TrackStatus.present);
  });
  test('unchanged root retires legacy missing saved policy-excluded rows before GC', () async {
    await f.repo.addLibraryFolder(uid, 'a');
    final source = await (f.db.select(
      f.db.sources,
    )..where((s) => s.uid.equals(uid))).getSingle();
    final stored = ScanCursor(
      caps: caps,
      folders: {
        'a': FolderCursor(rootEtag: 'same', gen: 1, fullAt: DateTime.utc(2026)),
      },
    );
    await f.db.customStatement('UPDATE source_mounts SET scan_cursor=?', [
      jsonEncode(stored.toJson()),
    ]);
    f.probes['a'] = const ScanProbe(caps: caps, rootEtag: 'same');

    Future<int> seedMissing(String uidStr, String locator, int inLib) =>
        f.db.customInsert(
          "INSERT INTO tracks(uid,source_id,locator,rel_path,title,status,in_library,lib,missing_since,added_at,updated_at) "
          "VALUES(?,?,?,?,'Song','missing',?,0,5,1,1)",
          variables: [
            Variable(uidStr),
            Variable(source.id),
            Variable(locator),
            Variable(locator),
            Variable(inLib),
          ],
        );

    final savedMp4 = await seedMissing('u-s-mp4', 'a/saved.mp4', 1);
    final unsavedMp4 = await seedMissing('u-u-mp4', 'a/unsaved.mp4', 0);
    final savedMp3 = await seedMissing('u-s-mp3', 'a/deleted.mp3', 1);

    expect(await runner.run(uid, CancelToken()), 0);
    final afterScan = {for (final t in await tracks()) t.id: t};
    expect(afterScan[savedMp4]!.status, TrackStatus.remote);
    expect(afterScan[savedMp4]!.missingSince, isNull);
    expect(afterScan[savedMp4]!.inLibrary, 1);
    expect(afterScan[unsavedMp4]!.status, TrackStatus.missing);
    expect(afterScan[unsavedMp4]!.missingSince, 5);
    expect(afterScan[savedMp3]!.status, TrackStatus.missing);
    expect(afterScan[savedMp3]!.missingSince, 5);

    await f.db.customStatement('UPDATE source_mounts SET last_scan_at=?', [
      5 + missingGraceMs,
    ]);
    await collectOrphanTracks(f.db, now: 5 + missingGraceMs + 1000);
    final afterGc = {for (final t in await tracks()) t.id: t};
    expect(afterGc.containsKey(savedMp4), isTrue);
    expect(afterGc.containsKey(unsavedMp4), isFalse);
    expect(afterGc.containsKey(savedMp3), isFalse);
  });
  test('runTrackGc repairs legacy missing saved policy-excluded rows under live roots before collecting', () async {
    await f.repo.addLibraryFolder(uid, 'a');
    await f.repo.addLibraryFolder(uid, 'gone');
    final source = await (f.db.select(
      f.db.sources,
    )..where((s) => s.uid.equals(uid))).getSingle();
    // Mark 'gone' as absent in the cursor while 'a' is a live root.
    await f.db.customStatement(
      'UPDATE source_mounts SET scan_cursor=?, last_scan_at=?',
      [
        jsonEncode({
          ...ScanCursor(
            caps: caps,
            folders: {
              'a': FolderCursor(
                rootEtag: 'same',
                gen: 1,
                fullAt: DateTime.utc(2026),
              ),
            },
          ).toJson(),
          'absent': ['gone'],
        }),
        5 + missingGraceMs,
      ],
    );

    Future<int> seedMissing(String uidStr, String locator, int inLib) =>
        f.db.customInsert(
          "INSERT INTO tracks(uid,source_id,locator,rel_path,title,status,in_library,lib,missing_since,added_at,updated_at) "
          "VALUES(?,?,?,?,'Song','missing',?,0,5,1,1)",
          variables: [
            Variable(uidStr),
            Variable(source.id),
            Variable(locator),
            Variable(locator),
            Variable(inLib),
          ],
        );

    final savedLive = await seedMissing('gc-s-live', 'a/saved.mp4', 1);
    final unsavedLive = await seedMissing('gc-u-live', 'a/unsaved.mp4', 0);
    final savedAbsent = await seedMissing('gc-s-abs', 'gone/saved.mp4', 1);
    final savedMp3 = await seedMissing('gc-s-mp3', 'a/deleted.mp3', 1);

    await runTrackGc(f.db, now: 5 + missingGraceMs + 1000);
    final remaining = {for (final t in await tracks()) t.id: t};
    expect(remaining.keys, [savedLive]);
    expect(remaining[savedLive]!.status, TrackStatus.remote);
    expect(remaining[savedLive]!.missingSince, isNull);
    expect(remaining.containsKey(unsavedLive), isFalse);
    expect(remaining.containsKey(savedAbsent), isFalse);
    expect(remaining.containsKey(savedMp3), isFalse);
  });
  test(
    'runTrackGc repairs a source of any kind that has a library folder',
    () async {
      final source = await f.db
          .into(f.db.sources)
          .insert(
            SourcesCompanion.insert(
              uid: 'third',
              kind: 'third',
              name: 'third',
              addedAt: 0,
              updatedAt: 0,
            ),
          );
      await f.db
          .into(f.db.sourceMounts)
          .insert(
            SourceMountsCompanion.insert(sourceId: Value(source), addedAt: 0),
          );
      await addRemoteLibraryFolder(f.db, source, 'a', 'a', 0);
      await f.db.customStatement(
        "INSERT INTO tracks(uid,source_id,locator,rel_path,title,status,in_library,lib,missing_since,added_at,updated_at) "
        "VALUES('third/a/v.mp4',?,'a/v.mp4','a/v.mp4','Song','missing',1,0,5,1,1)",
        [source],
      );

      await runTrackGc(f.db, now: 5 + missingGraceMs + 1000);
      expect((await tracks()).single.status, TrackStatus.remote);
    },
  );
  test('complete listing retires already-missing saved policy-excluded rows while keeping unsaved and non-excluded rows missing', () async {
    await f.repo.addLibraryFolder(uid, 'a');
    final source = await (f.db.select(
      f.db.sources,
    )..where((s) => s.uid.equals(uid))).getSingle();

    Future<int> seedMissing(String uidStr, String locator, int inLib) =>
        f.db.customInsert(
          "INSERT INTO tracks(uid,source_id,locator,rel_path,title,status,in_library,lib,missing_since,added_at,updated_at) "
          "VALUES(?,?,?,?,'Song','missing',?,0,5,1,1)",
          variables: [
            Variable(uidStr),
            Variable(source.id),
            Variable(locator),
            Variable(locator),
            Variable(inLib),
          ],
        );

    final savedMp4 = await seedMissing('m-s-mp4', 'a/saved.mp4', 1);
    final unsavedMp4 = await seedMissing('m-u-mp4', 'a/unsaved.mp4', 0);
    final savedMp3 = await seedMissing('m-s-mp3', 'a/gone.mp3', 1);

    await runner.run(uid, CancelToken());
    final byId = {for (final t in await tracks()) t.id: t};
    expect(byId[savedMp4]!.status, TrackStatus.remote);
    expect(byId[savedMp4]!.inLibrary, 1);
    expect(byId[savedMp4]!.lib, 1);
    expect(byId[savedMp4]!.missingSince, isNull);
    expect(byId[unsavedMp4]!.status, TrackStatus.missing);
    expect(byId[unsavedMp4]!.missingSince, 5);
    expect(byId[savedMp3]!.status, TrackStatus.missing);
    expect(byId[savedMp3]!.missingSince, 5);
  });
  test('confirmed 404 library folder marks saved policy-excluded rows missing instead of remote', () async {
    await f.repo.addLibraryFolder(uid, 'a');
    final source = await (f.db.select(
      f.db.sources,
    )..where((s) => s.uid.equals(uid))).getSingle();
    final mp4Id = await f.db.customInsert(
      "INSERT INTO tracks(uid,source_id,locator,rel_path,title,status,in_library,lib,added_at,updated_at) "
      "VALUES('gone-mp4',?,'a/saved.mp4','a/saved.mp4','Video','present',1,1,1,1)",
      variables: [Variable(source.id)],
    );
    final mp3Id = await f.db.customInsert(
      "INSERT INTO tracks(uid,source_id,locator,rel_path,title,status,in_library,lib,added_at,updated_at) "
      "VALUES('gone-mp3',?,'a/song.mp3','a/song.mp3','Audio','present',1,1,1,1)",
      variables: [Variable(source.id)],
    );
    final missingRoot = ListingRunner(f.db, Rejected(404));
    // First 404 records absence only; second 404 confirms the folder is gone.
    await missingRoot.run(uid, CancelToken());
    expect(
      {for (final t in await tracks()) t.id: t.status},
      {mp4Id: TrackStatus.present, mp3Id: TrackStatus.present},
    );
    await missingRoot.run(uid, CancelToken());
    expect(
      {for (final t in await tracks()) t.id: t.status},
      {mp4Id: TrackStatus.missing, mp3Id: TrackStatus.missing},
    );
  });
  test('repairLegacyMissingPolicyExcluded rolls back all chunks atomically and is idempotent', () async {
    await f.repo.addLibraryFolder(uid, 'a');
    final source = await (f.db.select(
      f.db.sources,
    )..where((s) => s.uid.equals(uid))).getSingle();
    await f.db.batch((batch) {
      for (var i = 0; i < 501; i++) {
        batch.customStatement(
          "INSERT INTO tracks(uid,source_id,locator,rel_path,title,status,in_library,lib,missing_since,added_at,updated_at) "
          "VALUES(?,?,?,?,'Song','missing',1,0,5,1,1)",
          ['chunk-$i', source.id, 'a/s$i.mp4', 'a/s$i.mp4'],
        );
      }
    });
    await f.db.customStatement(
      "CREATE TEMP TRIGGER fail_second_chunk BEFORE UPDATE ON tracks "
      "WHEN NEW.locator = 'a/s500.mp4' BEGIN SELECT RAISE(ABORT, 'chunk2'); END",
    );
    await expectLater(
      repairLegacyMissingPolicyExcluded(f.db, now: 1000),
      throwsA(anything),
    );
    // Chunk 1 must have rolled back with chunk 2: all 501 rows stay missing.
    final afterFail = await tracks();
    expect(
      afterFail.where((t) => t.status == TrackStatus.missing),
      hasLength(501),
    );
    expect(afterFail.where((t) => t.status == TrackStatus.remote), isEmpty);

    await f.db.customStatement('DROP TRIGGER fail_second_chunk');
    expect(await repairLegacyMissingPolicyExcluded(f.db, now: 1000), 501);
    final afterRepair = await tracks();
    expect(
      afterRepair.where((t) => t.status == TrackStatus.remote),
      hasLength(501),
    );

    // Second run is a clean idempotent no-op and does not rewrite updated_at.
    expect(await repairLegacyMissingPolicyExcluded(f.db, now: 2000), 0);
    expect((await tracks()).every((t) => t.updatedAt == 1000), isTrue);
  });
  test('repairLegacyMissingPolicyExcluded skips transactions when nothing needs repair and runs inside one when repairing', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final spy = _TxSpy();
    final db = AppDatabase(
      NativeDatabase.memory(setup: configureConnection).interceptWith(spy),
    );
    addTearDown(db.close);
    final sourceId = await db.customInsert(
      "INSERT INTO sources(uid,kind,name,added_at,updated_at) "
      "VALUES('dav-spy','webdav','WebDAV',1,1)",
    );
    await db.customInsert(
      "INSERT INTO source_mounts(source_id,root,added_at) VALUES(?,'https://dav.example',1)",
      variables: [Variable.withInt(sourceId)],
    );
    await db.customInsert(
      "INSERT INTO remote_library_folders(uid,source_id,folder_key,display_path,added_at,updated_at) "
      "VALUES('rf-1',?,'a','a',1,1)",
      variables: [Variable.withInt(sourceId)],
    );
    // Present audio and unsaved missing rows require no repair.
    await db.customInsert(
      "INSERT INTO tracks(uid,source_id,locator,rel_path,title,status,in_library,lib,added_at,updated_at) "
      "VALUES('p-1',?,'a/ok.mp3','a/ok.mp3','OK','present',1,1,1,1)",
      variables: [Variable.withInt(sourceId)],
    );
    await db.customInsert(
      "INSERT INTO tracks(uid,source_id,locator,rel_path,title,status,in_library,lib,missing_since,added_at,updated_at) "
      "VALUES('u-1',?,'a/unsaved.mp4','a/unsaved.mp4','Unsaved','missing',0,0,5,1,1)",
      variables: [Variable.withInt(sourceId)],
    );

    spy.reset();
    expect(await repairLegacyMissingPolicyExcluded(db, now: 1000), 0);
    expect(spy.transactions, 0);
    expect(spy.selects, hasLength(1));
    expect(spy.updates, isEmpty);

    // Seed a legacy missing saved .mp4 row: read + folder lookup + update run
    // together inside a single transaction.
    await db.customInsert(
      "INSERT INTO tracks(uid,source_id,locator,rel_path,title,status,in_library,lib,missing_since,added_at,updated_at) "
      "VALUES('s-1',?,'a/saved.mp4','a/saved.mp4','Saved','missing',1,0,5,1,1)",
      variables: [Variable.withInt(sourceId)],
    );
    spy.reset();
    expect(await repairLegacyMissingPolicyExcluded(db, now: 1000), 1);
    expect(spy.transactions, 1);
    expect(
      spy.selects.where((s) => s.sql.contains('source_mounts')),
      everyElement(predicate<({String sql, bool inTx})>((s) => s.inTx)),
    );
    final folderReads = spy.selects.where(
      (s) => s.sql.startsWith('SELECT * FROM remote_library_folders'),
    );
    expect(folderReads, isNotEmpty);
    expect(
      folderReads,
      everyElement(predicate<({String sql, bool inTx})>((s) => s.inTx)),
    );
    expect(spy.updates, isNotEmpty);
    expect(
      spy.updates,
      everyElement(predicate<({String sql, bool inTx})>((u) => u.inTx)),
    );

    // Subsequent call returns to the cheap no-transaction fast path.
    spy.reset();
    expect(await repairLegacyMissingPolicyExcluded(db, now: 2000), 0);
    expect(spy.transactions, 0);
    expect(spy.selects, hasLength(1));
    expect(spy.updates, isEmpty);
  });
}

class _TxSpy extends QueryInterceptor {
  int transactions = 0;
  final selects = <({String sql, bool inTx})>[];
  final updates = <({String sql, bool inTx})>[];

  void reset() {
    transactions = 0;
    selects.clear();
    updates.clear();
  }

  @override
  TransactionExecutor beginTransaction(QueryExecutor parent) {
    transactions++;
    return super.beginTransaction(parent);
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    selects.add((sql: statement, inTx: executor is TransactionExecutor));
    return super.runSelect(executor, statement, args);
  }

  @override
  Future<int> runUpdate(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    updates.add((sql: statement, inTx: executor is TransactionExecutor));
    return super.runUpdate(executor, statement, args);
  }
}

class Rejected extends FakeScanProvider {
  Rejected(this.status) : super(files: {});
  final int status;
  @override
  Future<Result<ScanProbe, SourceError>> probe(
    String folderKey, {
    required CancelToken cancel,
  }) async => Err(SourceError.fromStatus(status));
}

class MissingFolder extends FakeScanProvider {
  MissingFolder()
    : super(
        files: {
          'a': [],
          'b': [const RemoteEntry(locator: 'b/new.mp3', name: 'new')],
        },
      );
  @override
  Future<Result<ScanProbe, SourceError>> probe(
    String folderKey, {
    required CancelToken cancel,
  }) async => folderKey == 'a'
      ? Err(SourceError.fromStatus(404))
      : Ok(const ScanProbe(caps: caps));
}
