import 'dart:math';

import 'package:drift/drift.dart'
    show QueryExecutor, QueryInterceptor, Value, Variable, ApplyInterceptor;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/database/track_snapshot_batch.dart';

import 'support/test_db.dart';

/// A row with the title columns and a seeded-random subset of the optional
/// ones (explicit nulls included), like the cards of an online window.
TracksCompanion _row(
  int sourceId,
  String locator,
  Random rnd, {
  required int at,
  bool all = false,
}) {
  bool pick() => all || rnd.nextBool();
  final title = 'Title ${rnd.nextInt(5)} $locator';
  final withAlbum = pick();
  final nullArtist = !all && rnd.nextInt(6) == 0;
  final artist = 'Artist ${rnd.nextInt(5)}';
  return TracksCompanion(
    uid: Value(trackUid('source-$sourceId', locator)),
    sourceId: Value(sourceId),
    locator: Value(locator),
    relPath: Value(locator),
    title: Value(title),
    titleSearch: Value(title.toLowerCase()),
    titleSort: Value(title.toLowerCase()),
    artist: nullArtist
        ? const Value(null)
        : (pick() ? Value(artist) : const Value.absent()),
    artistSearch: nullArtist
        ? const Value(null)
        : (pick() ? Value(artist.toLowerCase()) : const Value.absent()),
    album: withAlbum ? const Value('Divide') : const Value.absent(),
    albumSearch: withAlbum ? const Value('divide') : const Value.absent(),
    albumTitleKey: withAlbum ? const Value('divide') : const Value.absent(),
    albumArtistKey: withAlbum
        ? const Value('ed sheeran')
        : const Value.absent(),
    durationMs: pick() ? Value(rnd.nextInt(300000)) : const Value.absent(),
    coverUrl: pick()
        ? Value('https://c.example.com/$locator')
        : const Value.absent(),
    year: pick() ? Value(1990 + rnd.nextInt(30)) : const Value.absent(),
    genre: all ? const Value('Pop') : const Value.absent(),
    genreKey: all ? const Value('pop') : const Value.absent(),
    addedAt: Value(at),
    updatedAt: Value(at),
  );
}

/// Records the bound-variable count of every statement that runs.
class _ArgCounter extends QueryInterceptor {
  final counts = <int>[];
  final inserts = <String>[];

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor e,
    String statement,
    List<Object?> args,
  ) {
    counts.add(args.length);
    if (statement.startsWith('INSERT INTO tracks')) inserts.add(statement);
    return super.runSelect(e, statement, args);
  }

  @override
  Future<int> runInsert(QueryExecutor e, String statement, List<Object?> args) {
    counts.add(args.length);
    if (statement.startsWith('INSERT INTO tracks')) inserts.add(statement);
    return super.runInsert(e, statement, args);
  }

  @override
  Future<int> runUpdate(QueryExecutor e, String statement, List<Object?> args) {
    counts.add(args.length);
    return super.runUpdate(e, statement, args);
  }

  @override
  Future<void> runCustom(
    QueryExecutor e,
    String statement,
    List<Object?> args,
  ) {
    counts.add(args.length);
    if (statement.startsWith('INSERT INTO tracks')) inserts.add(statement);
    return super.runCustom(e, statement, args);
  }
}

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDb());
  tearDown(() => db.close());

  Future<List<Map<String, Object?>>> dump(AppDatabase d) async => [
    for (final r
        in await d
            .customSelect('SELECT * FROM tracks ORDER BY source_id, locator')
            .get())
      {...r.data}..remove('id'),
  ];

  Future<List<Map<String, Object?>>> searchDump(AppDatabase d) async => [
    for (final r
        in await d
            .customSelect(
              'SELECT t.locator AS locator, f.* FROM track_search f '
              'JOIN tracks t ON t.id = f.rowid ORDER BY t.locator',
            )
            .get())
      r.data,
  ];

  Future<List<String>> matching(AppDatabase d, String q) async => [
    for (final r
        in await d
            .customSelect(
              'SELECT t.locator AS locator FROM track_search f '
              'JOIN tracks t ON t.id = f.rowid '
              'WHERE track_search MATCH ? ORDER BY t.locator',
              variables: [Variable.withString(q)],
            )
            .get())
      r.read<String>('locator'),
  ];

  Future<Map<int, String>> locatorsById(AppDatabase d) async => {
    for (final r
        in await d.customSelect('SELECT id, locator FROM tracks').get())
      r.read<int>('id'): r.read<String>('locator'),
  };

  /// Seeds one source the same way on any database; returns its id.
  Future<int> seed(AppDatabase d, String kind) async {
    final source = await addSource(d, kind: kind);
    await addTrack(d, source, locator: 'p0', rating: 70);
    await addAgedTrack(d, source, 'm0', TrackStatus.missing, at: 500);
    await addTrack(d, source, locator: 'h0', status: TrackStatus.hidden);
    await d.customStatement(
      "UPDATE tracks SET missing_since = 7 WHERE locator = 'h0'",
    );
    if (kind == SourceKind.local) {
      await addMount(d, source, root: '/m');
      await applyFolderExclusion(
        d,
        sourceId: source,
        folderKey: 'X',
        displayPath: 'X',
        now: 1,
      );
      // A row a live exclusion covers that is still present.
      await applyFolderExclusion(
        d,
        sourceId: source,
        folderKey: 'Z',
        displayPath: 'Z',
        now: 1,
      );
      await addTrack(d, source, locator: 'Z/c');
    }
    return source;
  }

  List<String> pool(String kind) => [
    for (var i = 0; i < 25; i++) 'n$i',
    'p0',
    'm0',
    'h0',
    if (kind == SourceKind.local) ...['X/a', 'X/b', 'Z/c', 'Y/a'],
  ];

  group('same rows as upsertTrackSnapshot', () {
    for (final kind in [SourceKind.plugin, SourceKind.local]) {
      test('$kind source, two passes with repeats', () async {
        final single = openTestDb();
        addTearDown(single.close);
        final sourceA = await seed(single, kind);
        final sourceB = await seed(db, kind);
        expect(sourceA, sourceB);
        for (var pass = 0; pass < 2; pass++) {
          final rnd = Random(pass + 1);
          final locators = pool(kind);
          final rows = [
            for (var i = 0; i < 70; i++)
              _row(
                sourceA,
                locators[rnd.nextInt(locators.length)],
                rnd,
                at: 2000 + pass * 100 + i,
              ),
          ];
          final expected = <String>[];
          for (final row in rows) {
            await upsertTrackSnapshot(single, single.tracks, row);
            expected.add(row.locator.value);
          }
          final ids = await upsertTrackSnapshots(db, db.tracks, rows);
          expect(ids, hasLength(rows.length));
          final byId = await locatorsById(db);
          expect([for (final id in ids) byId[id]], expected);
          expect(await dump(db), await dump(single));
          expect(await searchDump(db), await searchDump(single));
          for (final q in ['title*', 'artist*', 'divide*', '"title 3"*']) {
            expect(await matching(db, q), await matching(single, q));
          }
        }
      });
    }

    test('1000 rows of mixed columns', () async {
      final single = openTestDb();
      addTearDown(single.close);
      final source = await seed(single, SourceKind.plugin);
      await seed(db, SourceKind.plugin);
      final rnd = Random(9);
      final rows = [
        for (var i = 0; i < 1000; i++) _row(source, 'k$i', rnd, at: 3000),
      ];
      for (final row in rows) {
        await upsertTrackSnapshot(single, single.tracks, row);
      }
      final ids = await upsertTrackSnapshots(db, db.tracks, rows);
      expect(ids.toSet(), hasLength(1000));
      expect(await dump(db), await dump(single));
      expect(await searchDump(db), await searchDump(single));
    });
  });

  test('repeats merge: identity and added_at first, others latest', () async {
    final source = await addSource(db, kind: SourceKind.plugin);
    TracksCompanion r(int at, {Value<String?> artist = const Value.absent()}) =>
        TracksCompanion(
          uid: Value('uid-$at'),
          sourceId: Value(source),
          locator: const Value('a'),
          relPath: const Value('a'),
          title: Value('T$at'),
          titleSearch: Value('t$at'),
          artist: artist,
          artistSearch: artist,
          addedAt: Value(at),
          updatedAt: Value(at),
        );
    final ids = await upsertTrackSnapshots(db, db.tracks, [
      r(1, artist: const Value('First')),
      r(2),
      r(3),
    ]);
    expect(ids.toSet(), hasLength(1));
    final row = (await dump(db)).single;
    expect(row['uid'], 'uid-1');
    expect(row['added_at'], 1);
    expect(row['updated_at'], 3);
    expect(row['title'], 'T3');
    expect(row['artist'], 'First');
  });

  test('more rows than fit in one statement are all written', () async {
    final counter = _ArgCounter();
    final counted = AppDatabase(
      NativeDatabase.memory(setup: configureConnection).interceptWith(counter),
    );
    addTearDown(counted.close);
    for (final kind in [SourceKind.plugin, SourceKind.local]) {
      final source = await addSource(counted, kind: kind);
      final rnd = Random(3);
      final rows = [
        for (var i = 0; i < 150; i++)
          _row(source, '$kind-$i', rnd, at: 1, all: true),
      ];
      counter.counts.clear();
      counter.inserts.clear();
      final ids = await upsertTrackSnapshots(counted, counted.tracks, rows);
      final byId = await locatorsById(counted);
      expect(
        [for (final id in ids) byId[id]],
        [for (final row in rows) row.locator.value],
      );
      // 150 rows x 20+ columns is far over the limit: several INSERTs, each
      // within it, every other statement too.
      expect(counter.inserts.length, greaterThan(1), reason: kind);
      expect(counter.counts, isNotEmpty);
      expect(
        counter.counts.reduce(max),
        lessThanOrEqualTo(snapshotBatchMaxVariables),
        reason: '$kind: ${counter.counts}',
      );
    }
    expect(await dump(counted), hasLength(300));
  });

  test('an empty list needs no database', () async {
    final closed = openTestDb();
    await closed.close();
    expect(await upsertTrackSnapshots(closed, closed.tracks, []), isEmpty);
  });

  group('errors write nothing', () {
    late int source;
    late int other;
    late Random rnd;
    setUp(() async {
      source = await addSource(db, kind: SourceKind.plugin);
      other = await addSource(db, kind: SourceKind.plugin);
      rnd = Random(1);
    });

    Future<void> expectRefused(List<TracksCompanion> rows) async {
      await expectLater(
        upsertTrackSnapshots(db, db.tracks, rows),
        throwsArgumentError,
      );
      expect(await dump(db), isEmpty);
    }

    test('rows of two sources', () async {
      await expectRefused([
        _row(source, 'a', rnd, at: 1),
        _row(other, 'b', rnd, at: 1),
      ]);
    });

    test('a bad row after good ones', () async {
      await expectRefused([
        _row(source, 'a', rnd, at: 1),
        _row(source, 'b', rnd, at: 1).copyWith(status: const Value('present')),
      ]);
      await expectRefused([
        _row(source, 'a', rnd, at: 1),
        _row(
          source,
          'b',
          rnd,
          at: 1,
        ).copyWith(titleSearch: const Value.absent()),
      ]);
    });

    test('an unknown source', () async {
      await expectRefused([_row(9999, 'a', rnd, at: 1)]);
    });
  });

  test(
    'a uid collision in a later statement rolls back the earlier ones',
    () async {
      final source = await addSource(db, kind: SourceKind.plugin);
      await addTrack(db, source, locator: 'old', uid: 'taken');
      final rnd = Random(2);
      TracksCompanion plain(String l) => _row(source, l, rnd, at: 1).copyWith(
        artist: const Value.absent(),
        artistSearch: const Value.absent(),
        album: const Value.absent(),
        albumSearch: const Value.absent(),
        albumTitleKey: const Value.absent(),
        albumArtistKey: const Value.absent(),
        durationMs: const Value.absent(),
        coverUrl: const Value.absent(),
        year: const Value.absent(),
      );
      final rows = [
        plain('a'),
        plain('b'),
        // A different column set, so another statement; its uid is taken.
        plain('c').copyWith(
          uid: const Value('taken'),
          artist: const Value('X'),
          artistSearch: const Value('x'),
        ),
      ];
      await expectLater(
        upsertTrackSnapshots(db, db.tracks, rows),
        throwsConstraint('UNIQUE'),
      );
      expect([for (final r in await dump(db)) r['locator']], ['old']);
    },
  );

  test(
    'a watched full-text query sees the new titles, not a failed call',
    () async {
      final source = await addSource(db, kind: SourceKind.plugin);
      final seen = <List<String>>[];
      final sub = db
          .customSelect(
            'SELECT t.title AS title FROM track_search f '
            'JOIN tracks t ON t.id = f.rowid '
            "WHERE track_search MATCH 'blinding*' ORDER BY t.title",
            readsFrom: {db.trackSearch},
          )
          .watch()
          .map((rows) => [for (final r in rows) r.read<String>('title')])
          .listen(seen.add);
      addTearDown(sub.cancel);
      await pumpEventQueue();
      expect(seen.last, isEmpty);

      TracksCompanion titled(String locator, String title) => TracksCompanion(
        uid: Value('u-$locator'),
        sourceId: Value(source),
        locator: Value(locator),
        relPath: Value(locator),
        title: Value(title),
        titleSearch: Value(title.toLowerCase()),
        addedAt: const Value(1),
        updatedAt: const Value(1),
      );
      await addTrack(db, source, locator: 'old', uid: 'u-taken');
      await pumpEventQueue();
      final before = seen.length;
      // Fails inside the transaction: the second row has another column set
      // (another statement) and a uid that is taken.
      await expectLater(
        upsertTrackSnapshots(db, db.tracks, [
          titled('x', 'Blinding Lights'),
          titled('y', 'Blinding Rain').copyWith(
            uid: const Value('u-taken'),
            artist: const Value('A'),
            artistSearch: const Value('a'),
          ),
        ]),
        throwsConstraint('UNIQUE'),
      );
      await pumpEventQueue();
      // A rolled-back call may re-run the query, but never shows its rows.
      expect(
        seen.skip(before).every((r) => r.isEmpty),
        isTrue,
        reason: '$seen',
      );
      expect(
        await db
            .customSelect("SELECT 1 FROM tracks WHERE title LIKE 'Blinding%'")
            .get(),
        isEmpty,
      );

      await upsertTrackSnapshots(db, db.tracks, [
        titled('x', 'Blinding Lights'),
      ]);
      await pumpEventQueue();
      expect(seen.last, ['Blinding Lights']);
    },
  );
}
