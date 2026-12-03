import 'package:drift/drift.dart' show OrderingTerm, TableUpdate;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';

import '../library/scan/support/scan_fixtures.dart';
import 'support/test_db.dart';

void main() {
  late AppDatabase db;
  late int src;
  late int track;
  setUp(() async {
    db = openTestDb();
    src = await addSource(db);
    track = await addTrack(db, src, locator: 'a');
  });
  tearDown(() => db.close());

  Future<void> write(
    int id,
    List<TrackName> artists, {
    bool fresh = false,
  }) async {
    await db.transaction(
      () => writeTrackNames(
        db,
        id,
        TrackNames({TrackNameTable.artists: artists}),
        fresh: fresh,
      ),
    );
  }

  Future<List<TrackArtist>> rows() =>
      (db.select(db.trackArtists)
            ..where((t) => t.trackId.equals(track))
            ..orderBy([(t) => OrderingTerm.asc(t.position)]))
          .get();

  test('rows keep the tag order', () async {
    await write(track, [(key: 'b', name: 'B'), (key: 'a', name: 'A')]);
    final r = await rows();
    expect(r.map((e) => e.artistKey), ['b', 'a']);
    expect(r.map((e) => e.position), [0, 1]);
  });

  test('a repeated key keeps the first occurrence', () async {
    await write(track, [
      (key: 'x', name: 'First'),
      (key: 'y', name: 'Y'),
      (key: 'x', name: 'first'),
    ]);
    final r = await rows();
    expect(r.map((e) => e.artistName), ['First', 'Y']);
    expect(r.map((e) => e.position), [0, 1]);
  });

  test('replacing drops the old rows; empty list clears', () async {
    await write(track, [(key: 'a', name: 'A')]);
    await write(track, [(key: 'b', name: 'B')]);
    expect((await rows()).map((e) => e.artistKey), ['b']);
    await write(track, const []);
    expect(await rows(), isEmpty);
  });

  test('other tracks are untouched', () async {
    final other = await addTrack(db, src, locator: 'b');
    await write(other, [(key: 'a', name: 'A')]);
    await write(track, [(key: 'a', name: 'A')]);
    await write(track, const []);
    expect(await db.select(db.trackArtists).get(), hasLength(1));
  });

  test('an empty key throws and keeps the old rows', () async {
    await write(track, [(key: 'a', name: 'A')]);
    await expectLater(
      write(track, [(key: '', name: 'N')]),
      throwsArgumentError,
    );
    expect(await rows(), hasLength(1));
  });

  test('an unknown track fails the foreign key', () async {
    await expectLater(
      write(9999, [(key: 'a', name: 'A')]),
      throwsConstraint('FOREIGN KEY'),
    );
  });

  test('track_artists rows go before the track in the GC', () async {
    await db.customStatement(
      "UPDATE tracks SET status = 'missing', missing_since = 1 WHERE id = ?",
      [track],
    );
    await write(track, [(key: 'a', name: 'A')]);
    expect(await collectOrphanTracks(db, now: 1 + missingGraceMs), 1);
    expect(await db.select(db.trackArtists).get(), isEmpty);
    expect(await db.select(db.tracks).get(), isEmpty);
  });

  test('composers and genres go to their own tables', () async {
    await db.transaction(
      () => writeTrackNames(
        db,
        track,
        const TrackNames({
          TrackNameTable.composers: [
            (key: 'c', name: 'C'),
            (key: 'd', name: 'D'),
          ],
          TrackNameTable.genres: [(key: 'rock', name: 'Rock')],
        }),
        fresh: true,
      ),
    );
    final composers = await (db.select(
      db.trackComposers,
    )..orderBy([(t) => OrderingTerm.asc(t.position)])).get();
    expect(composers.map((e) => e.composerName), ['C', 'D']);
    expect(composers.map((e) => e.position), [0, 1]);
    expect((await db.select(db.trackGenres).get()).single.genreKey, 'rock');
    expect(await rows(), isEmpty);
  });

  test(
    'a list missing from the names clears its table when not fresh',
    () async {
      await db.transaction(
        () => writeTrackNames(
          db,
          track,
          const TrackNames({
            TrackNameTable.composers: [(key: 'c', name: 'C')],
          }),
          fresh: false,
        ),
      );
      await db.transaction(
        () => writeTrackNames(db, track, const TrackNames({}), fresh: false),
      );
      expect(await db.select(db.trackComposers).get(), isEmpty);
    },
  );

  test('fresh skips the DELETE, a changed list sends one per table', () async {
    final log = StatementLog();
    final logged = openLoggedDb(log);
    addTearDown(logged.close);
    final s = await addSource(logged);
    final t = await addTrack(logged, s, locator: 'x');
    Future<void> run(String key, {required bool fresh}) => logged.transaction(
      () => writeTrackNames(
        logged,
        t,
        TrackNames({
          for (final table in TrackNameTable.values)
            table: [(key: key, name: key.toUpperCase())],
        }),
        fresh: fresh,
      ),
    );
    await run('a', fresh: true);
    expect(log.updatesMatching('DELETE'), 0);
    await run('b', fresh: false);
    expect(log.updatesMatching('DELETE'), 3);
  });

  test('unchanged list sends no INSERT', () async {
    await write(track, [(key: 'a', name: 'A'), (key: 'b', name: 'B')]);
    await db.customStatement('CREATE TABLE touched (n INTEGER)');
    await db.customStatement(
      'CREATE TRIGGER touch AFTER INSERT ON track_artists '
      'BEGIN INSERT INTO touched VALUES (1); END',
    );
    await write(track, [(key: 'a', name: 'A'), (key: 'b', name: 'B')]);
    final n = await db.customSelect('SELECT COUNT(*) AS c FROM touched').get();
    expect(n.single.read<int>('c'), 0);
    expect((await rows()).map((r) => r.artistKey), ['a', 'b']);
  });

  test('a name-only change is rewritten', () async {
    await write(track, [(key: 'a', name: 'A')]);
    await write(track, [(key: 'a', name: 'Á')]);
    expect((await rows()).single.artistName, 'Á');
  });

  test('an order-only change is rewritten', () async {
    await write(track, [(key: 'a', name: 'A'), (key: 'b', name: 'B')]);
    await write(track, [(key: 'b', name: 'B'), (key: 'a', name: 'A')]);
    final r = await rows();
    expect(r.map((e) => e.artistKey), ['b', 'a']);
    expect(r.map((e) => e.position), [0, 1]);
  });

  test('more than one insert chunk of rows in one batch all land', () async {
    final t2 = await addTrack(db, src, locator: 'b');
    List<TrackName> many(String p) => [
      for (var i = 0; i < 700; i++) (key: '$p$i', name: 'N$i'),
    ];
    await db.transaction(
      () => writeTrackNamesBatch(db, [
        (
          trackId: track,
          names: TrackNames({
            TrackNameTable.artists: many('a'),
            TrackNameTable.genres: many('g'),
          }),
          fresh: true,
        ),
        (
          trackId: t2,
          names: TrackNames({TrackNameTable.artists: many('z')}),
          fresh: true,
        ),
      ]),
    );
    final a =
        await (db.select(db.trackArtists)
              ..where((t) => t.trackId.equals(track))
              ..orderBy([(t) => OrderingTerm.asc(t.position)]))
            .get();
    expect(a, hasLength(700));
    expect(a.map((e) => e.position), List.generate(700, (i) => i));
    expect(a.map((e) => e.artistKey), List.generate(700, (i) => 'a$i'));
    final z = await (db.select(
      db.trackArtists,
    )..where((t) => t.trackId.equals(t2))).get();
    expect(z, hasLength(700));
    expect(await db.select(db.trackGenres).get(), hasLength(700));
  });

  test('no notification is sent by the writer', () async {
    final seen = <Set<TableUpdate>>[];
    final sub = db.tableUpdates().listen(seen.add);
    addTearDown(sub.cancel);
    await pumpEventQueue();
    seen.clear();
    await write(track, [(key: 'a', name: 'A')]);
    await pumpEventQueue();
    expect(
      seen.expand((e) => e).where((u) => u.table.startsWith('track_')),
      isEmpty,
    );
  });
}
