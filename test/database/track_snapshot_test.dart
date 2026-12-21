import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/track_relocate.dart';
import 'package:hilody/src/database/track_snapshot_batch.dart';

import 'support/pro_like_database.dart';
import 'support/pro_like_database.drift.dart';
import 'support/test_db.dart';

TracksCompanion _row(
  int sourceId,
  String locator, {
  String title = 'Title',
  int at = 1000,
  String? uid,
}) => TracksCompanion.insert(
  uid: uid ?? trackUid('source-$sourceId', locator),
  sourceId: sourceId,
  locator: locator,
  relPath: locator,
  title: title,
  titleSearch: Value(title.toLowerCase()),
  addedAt: at,
  updatedAt: at,
);

void main() {
  late AppDatabase db;
  late int local;
  setUp(() async {
    db = openTestDb();
    local = await addSource(db);
  });
  tearDown(() => db.close());

  Future<Track> read(int id) =>
      (db.select(db.tracks)..where((t) => t.id.equals(id))).getSingle();

  Future<int> upsert(TracksCompanion row) =>
      upsertTrackSnapshot(db, db.tracks, row);

  test('single inserts salt reused paths across successive moves', () async {
    final source = await (db.select(
      db.sources,
    )..where((s) => s.id.equals(local))).getSingle();
    final row = _row(local, 'a', uid: trackUid(source.uid, 'a'));
    final ids = <String>{};
    for (final path in ['b', 'c', 'd']) {
      final id = await upsert(row);
      expect(await upsert(row), id);
      ids.add((await read(id)).uid);
      expect(
        await relocateTrack(db, local, id, path, path, 5),
        isA<Relocated>(),
      );
    }
    expect(ids, hasLength(3));
  });

  group('file database isolate UID fallback', () {
    late Directory dir;
    late File dbFile;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('hilody_uid_fallback_');
      dbFile = File('${dir.path}/hilody.db');
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test(
      'single upsert salts derived UID collisions across moves on file DB',
      () async {
        final fileDb = AppDatabase.file(dbFile);
        final sourceId = await addSource(fileDb, uid: 'src:file-single');
        final derived = trackUid('src:file-single', 'a.flac');
        final row = _row(sourceId, 'a.flac', uid: derived);

        final firstId = await upsertTrackSnapshot(fileDb, fileDb.tracks, row);
        expect(
          await relocateTrack(fileDb, sourceId, firstId, 'b.flac', 'b.flac', 2),
          isA<Relocated>(),
        );
        final secondId = await upsertTrackSnapshot(fileDb, fileDb.tracks, row);
        expect(secondId, isNot(firstId));

        final moved = await (fileDb.select(
          fileDb.tracks,
        )..where((t) => t.id.equals(firstId))).getSingle();
        final reused = await (fileDb.select(
          fileDb.tracks,
        )..where((t) => t.id.equals(secondId))).getSingle();
        expect(moved.uid, derived);
        expect(moved.locator, 'b.flac');
        expect(reused.uid, isNot(derived));
        expect(reused.uid, startsWith('trk:'));
        expect(reused.locator, 'a.flac');
        await fileDb.close();

        final reopened = AppDatabase.file(dbFile);
        addTearDown(reopened.close);
        final rows = await (reopened.select(reopened.tracks)).get();
        expect(rows, hasLength(2));
        expect(rows.map((r) => (r.locator, r.uid)).toSet(), {
          ('b.flac', derived),
          ('a.flac', reused.uid),
        });
      },
    );

    test(
      'batch upsert salts derived UID collisions after relocate on file DB',
      () async {
        final fileDb = AppDatabase.file(dbFile);
        addTearDown(fileDb.close);
        final sourceId = await addSource(fileDb, uid: 'src:file-batch');
        final derivedA = trackUid('src:file-batch', 'a.flac');
        final derivedC = trackUid('src:file-batch', 'c.flac');

        final firstIds = await upsertTrackSnapshots(fileDb, fileDb.tracks, [
          _row(sourceId, 'a.flac', uid: derivedA),
        ]);
        expect(
          await relocateTrack(
            fileDb,
            sourceId,
            firstIds.single,
            'b.flac',
            'b.flac',
            2,
          ),
          isA<Relocated>(),
        );

        final nextIds = await upsertTrackSnapshots(fileDb, fileDb.tracks, [
          _row(sourceId, 'a.flac', uid: derivedA),
          _row(sourceId, 'c.flac', uid: derivedC),
        ]);
        expect(nextIds, hasLength(2));
        expect(nextIds.first, isNot(firstIds.single));

        final all = await fileDb.select(fileDb.tracks).get();
        final byLocator = {for (final r in all) r.locator: r.uid};
        expect(byLocator['b.flac'], derivedA);
        expect(byLocator['a.flac'], isNot(derivedA));
        expect(byLocator['a.flac'], startsWith('trk:'));
        expect(byLocator['c.flac'], derivedC);
      },
    );

    test(
      'explicit non-derived UID collision still rethrows on file DB',
      () async {
        final fileDb = AppDatabase.file(dbFile);
        addTearDown(fileDb.close);
        final sourceId = await addSource(fileDb, uid: 'src:file-explicit');
        await upsertTrackSnapshot(
          fileDb,
          fileDb.tracks,
          _row(sourceId, 'a.flac', uid: 'trk:explicit-fixed'),
        );
        await expectLater(
          upsertTrackSnapshot(
            fileDb,
            fileDb.tracks,
            _row(sourceId, 'b.flac', uid: 'trk:explicit-fixed'),
          ),
          throwsConstraint('UNIQUE'),
        );
      },
    );
  });

  test('classification covers every column exactly once', () {
    final all = [
      ...trackIdentityColumns,
      ...trackSnapshotColumns,
      ...trackScanColumns,
      ...trackUserColumns,
      ...trackLifecycleColumns,
      ...trackDuplicateColumns,
      // Library membership: written by the membership writers and the
      // triggers, never by an upsert (the upsert rejects them, see
      // track_lib_triggers_test.dart).
      'in_library',
      'excluded_at',
      'lib',
    ];
    final actual = db.tracks.$columns.map((c) => c.name).toList();
    expect(all.toSet(), hasLength(all.length));
    expect(all.toSet(), actual.toSet());
  });

  test('title without title_search throws', () {
    final noTitleSearch = TracksCompanion(
      uid: const Value('u'),
      sourceId: Value(local),
      locator: const Value('a'),
      relPath: const Value('a'),
      title: const Value('T'),
      addedAt: const Value(1),
      updatedAt: const Value(1),
    );
    expect(upsert(noTitleSearch), throwsArgumentError);
  });

  test('album, album_title_key and album_artist_key go together', () async {
    final base = TracksCompanion(
      uid: const Value('u3'),
      sourceId: Value(local),
      locator: const Value('c'),
      relPath: const Value('c'),
      title: const Value('T'),
      titleSearch: const Value('t'),
      addedAt: const Value(1),
      updatedAt: const Value(1),
    );
    expect(upsert(base.copyWith(album: const Value('A'))), throwsArgumentError);
    expect(
      upsert(
        base.copyWith(album: const Value('A'), albumTitleKey: const Value('a')),
      ),
      throwsArgumentError,
    );
    expect(
      upsert(base.copyWith(albumArtistKey: const Value('x'))),
      throwsArgumentError,
    );
    // An empty album writes NULL keys, still together.
    await upsert(
      base.copyWith(
        album: const Value(null),
        albumTitleKey: const Value(null),
        albumArtistKey: const Value(null),
      ),
    );
  });

  test('composer and composer_search must be written together', () {
    final base = TracksCompanion(
      uid: const Value('u3'),
      sourceId: Value(local),
      locator: const Value('c'),
      relPath: const Value('c'),
      title: const Value('T'),
      titleSearch: const Value('t'),
      addedAt: const Value(1),
      updatedAt: const Value(1),
    );
    expect(
      upsert(base.copyWith(composer: const Value('C'))),
      throwsArgumentError,
    );
    expect(
      upsert(base.copyWith(composerSearch: const Value('c'))),
      throwsArgumentError,
    );
  });

  test('title_search without title throws', () {
    final base = TracksCompanion(
      uid: const Value('u2'),
      sourceId: Value(local),
      locator: const Value('b'),
      relPath: const Value('b'),
      addedAt: const Value(1),
      updatedAt: const Value(1),
    );
    expect(
      upsert(base.copyWith(titleSearch: const Value('t'))),
      throwsArgumentError,
    );
  });

  test(
    'an upsert of an existing row keeps dup_hidden and rewrites name_key',
    () async {
      final row = _row(local, 'a.flac').copyWith(nameKey: const Value('a'));
      final id = await upsert(row);
      await db.customStatement(
        'UPDATE tracks SET dup_hidden = 1 WHERE id = ?',
        [id],
      );
      expect(await upsert(row.copyWith(updatedAt: const Value(2000))), id);
      final after = await read(id);
      expect(after.dupHidden, 1);
      expect(after.nameKey, 'a');
      await upsert(row.copyWith(nameKey: const Value('b')));
      expect((await read(id)).nameKey, 'b');
      expect((await read(id)).dupHidden, 1);
    },
  );

  test('scan columns are written and rewritten', () async {
    final id = await upsert(
      _row(
        local,
        'a.flac',
      ).copyWith(tagsVersion: const Value(2), scanError: const Value('io')),
    );
    expect((await read(id)).tagsVersion, 2);
    await upsert(
      _row(local, 'a.flac', at: 2000).copyWith(scanError: const Value(null)),
    );
    final r = await read(id);
    expect((r.tagsVersion, r.scanError), (2, null));
  });

  test('a new file inside a live exclusion is inserted hidden', () async {
    await addMount(db, local, root: '/m');
    await applyFolderExclusion(
      db,
      sourceId: local,
      folderKey: 'A',
      displayPath: 'A',
      now: 1,
    );
    final inside = await upsert(_row(local, 'A/x.flac'));
    final outside = await upsert(_row(local, 'A B/x.flac'));
    expect((await read(inside)).status, TrackStatus.hidden);
    expect((await read(outside)).status, TrackStatus.present);
    await removeFolderExclusion(db, sourceId: local, folderKey: 'A', now: 2);
    expect((await read(inside)).status, TrackStatus.missing);
    await upsert(_row(local, 'A/x.flac', at: 3000));
    expect((await read(inside)).status, TrackStatus.present);
  });

  test('scan cycle keeps user data and clears missing_since', () async {
    final id = await upsert(_row(local, 'a.flac'));
    await (db.update(db.tracks)..where((t) => t.id.equals(id))).write(
      const TracksCompanion(rating: Value(80), lyricsOffsetMs: Value(250)),
    );
    await (db.update(db.tracks)..where((t) => t.id.equals(id))).write(
      const TracksCompanion(
        status: Value(TrackStatus.missing),
        missingSince: Value(500),
      ),
    );
    final before = await read(id);

    final again = await upsert(_row(local, 'a.flac', title: 'New', at: 2000));
    final after = await read(id);
    expect(again, id);
    expect(after.status, TrackStatus.present);
    expect(after.missingSince, isNull);
    expect(after.title, 'New');
    expect(after.updatedAt, 2000);
    expect(after.rating, 80);
    expect(after.lyricsOffsetMs, 250);
    expect(after.uid, before.uid);
    expect(after.addedAt, before.addedAt);
  });

  test('a hidden row stays hidden on rescan', () async {
    final id = await upsert(_row(local, 'a.flac'));
    await (db.update(db.tracks)..where((t) => t.id.equals(id))).write(
      const TracksCompanion(
        status: Value(TrackStatus.hidden),
        missingSince: Value(7),
      ),
    );
    await upsert(_row(local, 'a.flac', title: 'New', at: 2000));
    final row = await read(id);
    expect(row.status, TrackStatus.hidden);
    expect(row.title, 'New');
    expect(row.missingSince, 7);
  });

  group('plugin source', () {
    late int plugin;
    setUp(() async => plugin = await addSource(db, kind: SourceKind.plugin));

    test('rows are remote on insert and on conflict', () async {
      final id = await upsert(_row(plugin, 'x1'));
      expect((await read(id)).status, TrackStatus.remote);
      await upsert(_row(plugin, 'x1', title: 'Changed', at: 3000));
      final row = await read(id);
      expect(row.status, TrackStatus.remote);
      expect(row.title, 'Changed');
      expect(row.updatedAt, 3000);
    });

    test('a present plugin row becomes remote', () async {
      final id = await addTrack(db, plugin, locator: 'x1');
      await upsert(_row(plugin, 'x1'));
      expect((await read(id)).status, TrackStatus.remote);
    });
  });

  test('a caller-set status is rejected', () {
    expect(
      upsert(_row(local, 'a.flac').copyWith(status: const Value('present'))),
      throwsArgumentError,
    );
  });

  test('user and lifecycle columns are rejected', () {
    expect(
      upsert(_row(local, 'a.flac').copyWith(rating: const Value(5))),
      throwsArgumentError,
    );
    expect(
      upsert(_row(local, 'a.flac').copyWith(missingSince: const Value(5))),
      throwsArgumentError,
    );
  });

  test('a partial companion keeps other snapshot fields', () async {
    final id = await upsert(
      _row(
        local,
        'a.flac',
      ).copyWith(artist: const Value('Artist'), year: const Value(1999)),
    );
    // Only the required insert fields: other snapshot fields stay stored.
    await upsert(
      _row(local, 'a.flac', title: 'Only title', at: 5, uid: 'ignored'),
    );
    final row = await read(id);
    expect(row.title, 'Only title');
    expect(row.artist, 'Artist');
    expect(row.year, 1999);
    expect(row.uid, trackUid('source-$local', 'a.flac'));
  });

  test('an explicit null writes null', () async {
    final id = await upsert(
      _row(local, 'a.flac').copyWith(artist: const Value('A')),
    );
    await upsert(_row(local, 'a.flac').copyWith(artist: const Value(null)));
    expect((await read(id)).artist, isNull);
  });

  test(
    'release tag columns are written and rewritten by snapshot upsert',
    () async {
      final id = await upsert(
        _row(local, 'a.flac').copyWith(
          compilation: const Value(true),
          releaseType: const Value('compilation'),
          mbAlbumId: const Value('11111111-2222-3333-4444-555555555555'),
        ),
      );
      final first = await read(id);
      expect(first.compilation, isTrue);
      expect(first.releaseType, 'compilation');
      expect(first.mbAlbumId, '11111111-2222-3333-4444-555555555555');

      await upsert(
        _row(local, 'a.flac', at: 2000).copyWith(
          compilation: const Value(false),
          releaseType: const Value('single'),
          mbAlbumId: const Value(null),
        ),
      );
      final second = await read(id);
      expect(second.compilation, isFalse);
      expect(second.releaseType, 'single');
      expect(second.mbAlbumId, isNull);
    },
  );

  test('locators differing only by normalization form coexist', () async {
    final nfc = await upsert(_row(local, 'café.flac'));
    final nfd = await upsert(_row(local, 'café.flac'));
    expect(nfc, isNot(nfd));
    expect(await db.select(db.tracks).get(), hasLength(2));
  });

  group('inside a Pro-like transaction', () {
    late ProLikeDatabase pro;
    setUp(() async {
      pro = ProLikeDatabase.connect(db.sharedConnection);
      addTearDown(pro.close);
      await db.customSelect('SELECT 1').get();
      await pro.createOwnTables();
    });

    test('upsert and a Pro insert commit together', () async {
      await pro.transaction(() async {
        final id = await upsertTrackSnapshot(
          pro,
          pro.tracks,
          _row(local, 'a.flac'),
        );
        await pro
            .into(pro.proLikeNotes)
            .insert(ProLikeNotesCompanion.insert(trackId: id, body: 'n'));
      });
      expect(await db.select(db.tracks).get(), hasLength(1));
      expect(await pro.select(pro.proLikeNotes).get(), hasLength(1));
    });

    test('a throw rolls both back', () async {
      await expectLater(
        pro.transaction(() async {
          final id = await upsertTrackSnapshot(
            pro,
            pro.tracks,
            _row(local, 'a.flac'),
          );
          await pro
              .into(pro.proLikeNotes)
              .insert(ProLikeNotesCompanion.insert(trackId: id, body: 'n'));
          throw StateError('boom');
        }),
        throwsStateError,
      );
      expect(await db.select(db.tracks).get(), isEmpty);
      expect(await pro.select(pro.proLikeNotes).get(), isEmpty);
    });
  });
}
