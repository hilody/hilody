import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/data/home/home_repository.dart';
import 'package:kanaru/src/library/domain/home/home_limits.dart';
import 'package:kanaru/src/library/domain/home/home_windows.dart';

import '../../../database/support/test_db.dart';
import 'home_scale_fixture.dart';

/// Every shelf read, ids and rows together, against the cost of loading the
/// rows of the same ids. A read that scans a table (a plan the EXPLAIN test
/// also forbids) costs many times that; the budget is relative, so a slow
/// runner moves both sides. The absolute budget is the local benchmark.
Future<int> _micros(Future<void> Function() body) async {
  final sw = Stopwatch()..start();
  await body();
  return sw.elapsedMicroseconds;
}

void main() {
  final now = DateTime(2026, 12, 9, 12);

  Future<void> check(
    String name, {
    required int library,
    required int remote,
    required int played,
    required int perTrack,
    double remoteShare = 0.25,
    int artists = 1500,
    bool localPlaysRecent = false,
    int? artistCards,
  }) async {
    test(name, () async {
      final db = openTestDb();
      addTearDown(db.close);
      final repo = HomeRepository(db);
      await seedScale(
        db,
        library: library,
        remote: remote,
        played: played,
        perTrack: perTrack,
        remoteShare: remoteShare,
        artists: artists,
        localPlaysRecent: localPlaysRecent,
        now: now,
      );
      final memories = memoriesWindow(now);
      final since = addedWindowSince(HomeAddedWindow.day30, now);

      // The rows of 20 songs: what every shelf adds on top of its id read.
      final ids = await repo.recentTrackIds(homeShelfLimit);
      expect(ids, isNotEmpty, reason: await countsOf(db));
      Future<void> rows() => repo.trackInfos(ids);
      // Albums and artists always look through the recency window (the newest
      // 5000 played songs joined to their tracks), so their baseline does the
      // same work with no grouping: one plain read of that window, then the
      // rows. A grouping or a card read that is out of line, or one that scans
      // a table, is far above it.
      Future<void> windowAndRows() async {
        await db
            .customSelect(
              'SELECT t.id FROM play_stats w CROSS JOIN tracks t '
              'ON t.id = w.track_id WHERE w.last_played_at IS NOT NULL '
              'ORDER BY w.last_played_at DESC LIMIT $homeRecencyCap',
            )
            .get();
        await rows();
      }

      final baselines = <String, Future<void> Function()>{
        'albums': windowAndRows,
        'artists': windowAndRows,
      };

      final shelves = <String, Future<void> Function()>{
        'recent': () async =>
            repo.trackInfos(await repo.recentTrackIds(homeShelfLimit)),
        'memories': () async => repo.trackInfos(
          await repo.memoryTrackIds(
            memories.start,
            memories.end,
            homeShelfLimit,
          ),
        ),
        'added': () async => repo.trackInfos(
          await repo.addedTrackIds(since: since, limit: homeShelfLimit),
        ),
        'albums': () async =>
            repo.albumSummaries(await repo.recentAlbumKeys(homeShelfLimit)),
        'artists': () async =>
            repo.artistSummaries(await repo.recentArtistKeys(homeShelfLimit)),
        'see-all ids': () async => repo.addedTrackIds(limit: homeSeeAllCap),
      };

      // The cannot-fill shape must return its library artists, or the
      // summary reads below would time nothing.
      if (artistCards != null) {
        expect(
          (await repo.recentArtistKeys(homeShelfLimit)).length,
          artistCards,
        );
        expect(await repo.recentAlbumKeys(homeShelfLimit), isNotEmpty);
      }
      for (final e in shelves.entries) {
        await e.value();
      }
      // Baseline and shelf are timed in turns, several rounds, and compared by
      // their fastest run: load that comes and goes hits both sides, and a
      // shelf that scans a table is slow in every round.
      for (final e in shelves.entries) {
        var base = 1 << 30;
        var took = 1 << 30;
        for (var round = 0; round < 7; round++) {
          base = math.min(base, await _micros(baselines[e.key] ?? rows));
          took = math.min(took, await _micros(e.value));
        }
        expect(
          took,
          lessThanOrEqualTo(base * 5),
          reason: '${e.key} ${took}us vs its baseline ${base}us',
        );
      }
    }, timeout: const Timeout(Duration(minutes: 3)));
  }

  check(
    'shelves cost a few row loads, not a table scan',
    library: 100000,
    remote: 6000,
    played: 4000,
    perTrack: 4,
  );
  check(
    'shelves that cannot fill (almost all plays online) stay cheap too',
    library: 3000,
    remote: 6000,
    played: 4000,
    perTrack: 4,
    remoteShare: 0.99,
    artists: 15,
    localPlaysRecent: true,
    artistCards: 15,
  );
}
