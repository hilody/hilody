import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/library/data/search/track_lookup_query.dart';

import '../../database/support/test_db.dart';
import 'search_test_support.dart';

void main() {
  late AppDatabase db;
  late int src;
  late TrackLookupQuery lookup;

  setUp(() async {
    db = openTestDb();
    src = await addSource(db, root: '/music');
    lookup = TrackLookupQuery(db);
  });
  tearDown(() => db.close());

  test('hidden, missing, remote and dup-hidden ids are absent', () async {
    final ok = await addSearchTrack(db, src, locator: 'a', title: 'A');
    final hidden = await addSearchTrack(
      db,
      src,
      locator: 'b',
      title: 'B',
      status: TrackStatus.hidden,
    );
    final missing = await addSearchTrack(
      db,
      src,
      locator: 'c',
      title: 'C',
      status: TrackStatus.missing,
    );
    final remote = await addSearchTrack(
      db,
      src,
      locator: 'd',
      title: 'D',
      status: TrackStatus.remote,
    );
    final dup = await addSearchTrack(db, src, locator: 'e', title: 'E');
    await db.customStatement(
      'UPDATE tracks SET dup_hidden = 1 WHERE id = $dup',
    );

    final r = await lookup.visibleOf([ok, hidden, missing, remote, dup, 9999]);
    expect([for (final t in r.visible) t.id.value], [ok]);
    expect(r.absent, [hidden, missing, remote, dup, 9999]);
  });

  test(
    'playableOf takes online songs, never hidden or dup-hidden ones',
    () async {
      final ok = await addSearchTrack(db, src, locator: 'a', title: 'A');
      final hidden = await addSearchTrack(
        db,
        src,
        locator: 'b',
        title: 'B',
        status: TrackStatus.hidden,
      );
      final missing = await addSearchTrack(
        db,
        src,
        locator: 'c',
        title: 'C',
        status: TrackStatus.missing,
      );
      final remote = await addSearchTrack(
        db,
        src,
        locator: 'd',
        title: 'D',
        status: TrackStatus.remote,
      );
      final dup = await addSearchTrack(db, src, locator: 'e', title: 'E');
      await db.customStatement(
        'UPDATE tracks SET dup_hidden = 1 WHERE id = $dup',
      );

      final r = await lookup.playableOf([
        remote,
        ok,
        hidden,
        missing,
        dup,
        9999,
      ]);
      expect([for (final t in r.visible) t.id.value], [remote, ok]);
      expect(r.absent, [hidden, missing, dup, 9999]);
    },
  );

  test(
    'savableOf takes Library and non-dup-hidden remote songs, refuses excluded '
    'local files, and counts only online songs new to the Library',
    () async {
      final ok = await addSearchTrack(db, src, locator: 'a', title: 'A');
      final excluded = await addSearchTrack(
        db,
        src,
        locator: 'excl',
        title: 'Excluded',
      );
      await db.customStatement(
        'UPDATE tracks SET excluded_at = 1000 WHERE id = $excluded',
      );
      final hidden = await addSearchTrack(
        db,
        src,
        locator: 'b',
        title: 'B',
        status: TrackStatus.hidden,
      );
      final missing = await addSearchTrack(
        db,
        src,
        locator: 'c',
        title: 'C',
        status: TrackStatus.missing,
      );
      final remoteNew = await addSearchTrack(
        db,
        src,
        locator: 'd',
        title: 'D',
        status: TrackStatus.remote,
      );
      final remoteInLib = await addSearchTrack(
        db,
        src,
        locator: 'd2',
        title: 'D2',
        status: TrackStatus.remote,
      );
      await db.customStatement(
        'UPDATE tracks SET in_library = 1 WHERE id = $remoteInLib',
      );
      final remoteDup = await addSearchTrack(
        db,
        src,
        locator: 'd3',
        title: 'D3',
        status: TrackStatus.remote,
      );
      await db.customStatement(
        'UPDATE tracks SET dup_hidden = 1 WHERE id = $remoteDup',
      );
      final dupLocal = await addSearchTrack(db, src, locator: 'e', title: 'E');
      await db.customStatement(
        'UPDATE tracks SET dup_hidden = 1 WHERE id = $dupLocal',
      );

      final r = await lookup.savableOf([
        remoteNew,
        ok,
        remoteInLib,
        remoteNew,
        excluded,
        hidden,
        missing,
        remoteDup,
        dupLocal,
        9999,
      ]);
      expect(
        [for (final t in r.visible) t.id.value],
        [remoteNew, ok, remoteInLib],
      );
      expect(r.absent, [excluded, hidden, missing, remoteDup, dupLocal, 9999]);
      expect(r.newToLibrary, 1);
    },
  );

  test('visible ids keep input order', () async {
    final a = await addSearchTrack(
      db,
      src,
      locator: 'a',
      title: 'A',
      artist: 'X',
      album: 'Y',
      year: 1999,
    );
    final b = await addSearchTrack(db, src, locator: 'b', title: 'B');
    final c = await addSearchTrack(db, src, locator: 'c', title: 'C');
    final r = await lookup.visibleOf([c, a, b, a]);
    expect([for (final t in r.visible) t.id.value], [c, a, b]);
    final hit = r.visible[1];
    expect((hit.title, hit.artist, hit.album, hit.year), ('A', 'X', 'Y', 1999));
    expect(r.absent, isEmpty);
  });

  test('empty input gives empty result', () async {
    final r = await lookup.visibleOf(const []);
    expect(r.visible, isEmpty);
    expect(r.absent, isEmpty);
  });

  test('over 999 ids chunked', () async {
    final real = await addSearchTrack(db, src, locator: 'a', title: 'A');
    final ids = [for (var i = 0; i < 2500; i++) 100000 + i, real];
    final r = await lookup.visibleOf(ids);
    expect([for (final t in r.visible) t.id.value], [real]);
    expect(r.absent, hasLength(2500));
    expect(r.absent.first, 100000);
  });
}
