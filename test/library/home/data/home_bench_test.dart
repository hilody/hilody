import 'dart:io' show Platform;

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/data/home/home_repository.dart';
import 'package:kanaru/src/library/domain/home/home_limits.dart';
import 'package:kanaru/src/library/domain/home/home_windows.dart';

import '../../../database/support/test_db.dart';
import 'home_scale_fixture.dart';

/// Local benchmark, not a CI gate: `HOME_BENCH=1 flutter test <this file>`.
/// Each shelf read under 50 ms, the five together under 150 ms, a see-all id
/// list under 50 ms (median of three, in-memory database on Linux).
final _on = Platform.environment['HOME_BENCH'] == '1';

void main() {
  final now = DateTime(2026, 12, 9, 12);

  void shape(
    String name, {
    required int library,
    required int remote,
    required int played,
    required int perTrack,
    required double remoteShare,
    required int artists,
    bool localPlaysRecent = false,
    int? artistCards,
    int? unevenArtists,
    bool libraryAddedLately = false,
  }) {
    test(
      name,
      () async {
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
          unevenArtists: unevenArtists,
          libraryAddedLately: libraryAddedLately,
          now: now,
        );
        // ignore: avoid_print
        print('[$name] ${await countsOf(db)}');
        final memories = memoriesWindow(now);
        final since = addedWindowSince(HomeAddedWindow.day30, now);
        final shelves = <String, Future<void> Function()>{
          'recent': () async =>
              repo.trackInfos(await repo.recentTrackIds(homeShelfLimit)),
          'added': () async => repo.trackInfos(
            await repo.addedTrackIds(since: since, limit: homeShelfLimit),
          ),
          'memories': () async => repo.trackInfos(
            await repo.memoryTrackIds(
              memories.start,
              memories.end,
              homeShelfLimit,
            ),
          ),
          'albums': () async =>
              repo.albumSummaries(await repo.recentAlbumKeys(homeShelfLimit)),
          'artists': () async =>
              repo.artistSummaries(await repo.recentArtistKeys(homeShelfLimit)),
        };
        // A shelf that came back empty would time nothing: say what filled.
        final filled = {
          'recent': (await repo.recentTrackIds(homeShelfLimit)).length,
          'added': (await repo.addedTrackIds(
            since: since,
            limit: homeShelfLimit,
          )).length,
          'memories': (await repo.memoryTrackIds(
            memories.start,
            memories.end,
            homeShelfLimit,
          )).length,
          'albums': (await repo.recentAlbumKeys(homeShelfLimit)).length,
          'artists': (await repo.recentArtistKeys(homeShelfLimit)).length,
        };
        // ignore: avoid_print
        print('[$name] rows per shelf: $filled');
        // Every shelf must have rows, or its read would time nothing.
        expect(filled['added'], greaterThan(0), reason: '$filled');
        expect(filled['memories'], greaterThan(0), reason: '$filled');
        if (artistCards != null) {
          expect(filled['artists'], artistCards, reason: '$filled');
          expect(filled['albums'], greaterThan(0), reason: '$filled');
        }
        for (final e in shelves.entries) {
          await e.value();
        }
        var total = 0;
        for (final e in shelves.entries) {
          final us = await median3(e.value);
          total += us;
          // ignore: avoid_print
          print('[$name] ${e.key}: ${(us / 1000).toStringAsFixed(1)} ms');
          expect(us, lessThan(50000), reason: '${e.key} ${us}us');
        }
        final all = await median3(() async {
          for (final e in shelves.values) {
            await e();
          }
        });
        final ids = await median3(
          () async => repo.addedTrackIds(limit: homeSeeAllCap),
        );
        // ignore: avoid_print
        print(
          '[$name] five together: ${(all / 1000).toStringAsFixed(1)} ms '
          '(sum of medians ${(total / 1000).toStringAsFixed(1)} ms), '
          'see-all id list: ${(ids / 1000).toStringAsFixed(1)} ms',
        );
        expect(all, lessThan(150000), reason: 'five together ${all}us');
        expect(ids, lessThan(50000), reason: 'see-all ids ${ids}us');
      },
      skip: _on ? false : 'set HOME_BENCH=1',
      timeout: const Timeout(Duration(minutes: 10)),
    );
  }

  shape(
    'mixed library',
    library: 100000,
    remote: 20000,
    played: 20000,
    perTrack: 10,
    remoteShare: 0.25,
    artists: 1500,
  );
  // A listener who streams: few songs of their own (15 artists), many online.
  shape(
    'online listener',
    library: 3000,
    remote: 20000,
    played: 20000,
    perTrack: 10,
    remoteShare: 0.995,
    artists: 15,
    localPlaysRecent: true,
    artistCards: 15,
    libraryAddedLately: true,
  );

  // Big collections are uneven: a few artists own thousands of songs. The
  // artist and album cards must stay inside the budget there too.
  shape(
    'uneven library',
    library: 100000,
    remote: 20000,
    played: 20000,
    perTrack: 10,
    remoteShare: 0.25,
    artists: 2000,
    unevenArtists: 2000,
  );
}
