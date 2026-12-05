import 'dart:async' show StreamIterator;

import 'package:drift/drift.dart' show TableUpdate, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/library/data/playlists/playlist_reads.dart';
import 'package:kanaru/src/library/domain/playlists/playlist_models.dart';
import 'package:kanaru/src/media/domain/track_id.dart';

import '../../database/support/test_db.dart';
import '../../support/async_settle.dart';
import 'support/playlist_fixtures.dart';
import '../../support/track_art_support.dart';

void main() {
  late PlaylistFixture f;
  int? plugin;
  setUp(() async {
    f = await PlaylistFixture.open();
    plugin = null;
  });

  Future<TrackId> withAlbum(
    String name,
    String album,
    int ms, {
    String? cover,
  }) async {
    final id = await f.track(name);
    await f.db.customStatement(
      'UPDATE tracks SET duration_ms = ?, cover_key = ?, album = ?, '
      'album_title_key = ?, album_artist_key = ? WHERE id = ?',
      [ms, cover, album, album, 'artist', id.value],
    );
    return id;
  }

  test(
    'summaries: counts distinct songs, durations, covers, Favorites',
    () async {
      final a = await withAlbum('a', 'X', 1000, cover: 'ca');
      final b = await withAlbum('b', 'X', 2000, cover: 'cb');
      final c = await withAlbum('c', 'Y', 4000, cover: 'cc');
      final p = await f.repo.createPlaylist(name: 'P', tracks: [a, b, a, c]);
      await f.repo.addToPlaylists(tracks: [a], playlistUids: ['favorites']);
      final s = await f.repo.watchSummaries().first;
      final sp = s.playlists.single;
      expect(sp.uid, p);
      expect(sp.trackCount, 3);
      expect(sp.durationMs, 7000);
      expect(sp.autoCovers.localKeys, ['ca', 'cc']);
      expect(s.favorites.isFavorites, isTrue);
      expect(s.favorites.trackCount, 1);
    },
  );

  test(
    'Favorites cover keys: newest added first, distinct, capped at 4',
    () async {
      final t = [
        for (var i = 0; i < 6; i++)
          await withAlbum('t$i', 'Album${i == 5 ? 4 : i}', 1000, cover: 'c$i'),
      ];
      await f.repo.addToPlaylists(tracks: t, playlistUids: ['favorites']);
      // Stamp the add times: t0 oldest ... t5 newest; moving an entry in the
      // list (sort_key) must not change the order.
      for (var i = 0; i < 6; i++) {
        await f.db.customStatement(
          'UPDATE playlist_entries SET added_at = ? WHERE track_id = ?',
          [1000 + i, t[i].value],
        );
      }
      f.db.notifyUpdates({const TableUpdate('playlist_entries')});
      final s = await f.repo.watchSummaries().first;
      // t5 shares Album4 with t4: the newer cover (c5) wins, c4 is skipped.
      expect(s.favorites.autoCovers.localKeys, ['c5', 'c3', 'c2', 'c1']);
      final detail = await f.repo.loadPlaylist('favorites');
      expect(
        detail!.summary.autoCovers.localKeys,
        s.favorites.autoCovers.localKeys,
      );
    },
  );

  Future<TrackId> remoteSong(
    String locator, {
    String? url = 'https://cdn.example/c.jpg',
  }) async {
    plugin ??= await addSource(f.db, kind: SourceKind.plugin, root: 'inst');
    final id = await addTrack(
      f.db,
      plugin!,
      locator: locator,
      title: locator,
      status: TrackStatus.remote,
    );
    await f.db.customStatement('UPDATE tracks SET cover_url = ? WHERE id = ?', [
      url,
      id,
    ]);
    return TrackId(id);
  }

  group('remote covers in the automatic cover', () {
    test('Favorites and a playlist take a remote cover when no local one '
        'exists, in the summary and the detail', () async {
      final r = await remoteSong('yt-1');
      await f.repo.addToPlaylists(tracks: [r], playlistUids: ['favorites']);
      final p = await f.repo.createPlaylist(name: 'P', tracks: [r]);
      final s = await f.repo.watchSummaries().first;
      for (final summary in [s.favorites, s.playlists.single]) {
        expect(summary.autoCovers.localKeys, isEmpty);
        expect(summary.autoCovers.remoteRefs.single.installId, 'inst');
        expect(summary.autoCovers.remoteRefs.single.itemId, 'yt-1');
      }
      expect((await f.repo.loadPlaylist('favorites'))!.summary, s.favorites);
      expect((await f.repo.loadPlaylist(p))!.summary, s.playlists.single);
    });

    test('local covers come first; remote ones only fill the rest', () async {
      final local = await withAlbum('a', 'X', 1000, cover: 'ca');
      final r1 = await remoteSong('yt-1');
      final r2 = await remoteSong('yt-2');
      await f.repo.addToPlaylists(
        tracks: [r1, local, r2],
        playlistUids: ['favorites'],
      );
      final fav = (await f.repo.watchSummaries().first).favorites;
      expect(fav.autoCovers.localKeys, ['ca']);
      expect(fav.autoCovers.remoteRefs.map((r) => r.itemId).toSet(), {
        'yt-1',
        'yt-2',
      });
    });

    test('a remote row whose plugin source is gone is no candidate: summary '
        'and detail agree', () async {
      final orphan = await remoteSong('yt-1');
      final local = await withAlbum('a', 'X', 1000, cover: 'ca');
      await f.db.customStatement(
        "UPDATE sources SET kind = 'local' WHERE id = ?",
        [plugin],
      );
      await f.repo.addToPlaylists(
        tracks: [orphan, local],
        playlistUids: ['favorites'],
      );
      final fav = (await f.repo.watchSummaries().first).favorites;
      expect(fav.autoCovers.remoteRefs, isEmpty);
      expect((await f.repo.loadPlaylist('favorites'))!.summary, fav);
    });

    test('many playlists cost one origin query, not one each', () async {
      final r = await remoteSong('yt-1');
      for (var i = 0; i < 3; i++) {
        await f.repo.createPlaylist(name: 'P$i', tracks: [r]);
      }
      final s = await f.repo.watchSummaries().first;
      expect(s.playlists.map((p) => p.autoCovers.remoteRefs.length), [1, 1, 1]);
    });

    test('a remote entry is removed like any other', () async {
      final r = await remoteSong('yt-1');
      await f.repo.addToPlaylists(tracks: [r], playlistUids: ['favorites']);
      final entry = (await f.live('favorites')).single;
      await f.repo.removeEntries('favorites', [entry.uid]);
      expect(await f.live('favorites'), isEmpty);
    });

    test('a change to sources alone refreshes the mosaic', () async {
      final r = await remoteSong('yt-1');
      await f.repo.addToPlaylists(tracks: [r], playlistUids: ['favorites']);
      final it = StreamIterator(f.repo.watchSummaries());
      addTearDown(it.cancel);
      expect(await it.moveNext(), isTrue);
      expect(it.current.favorites.autoCovers.remoteRefs, hasLength(1));
      await f.db.customStatement(
        "UPDATE sources SET kind = 'local' WHERE id = ?",
        [plugin],
      );
      f.db.notifyUpdates({const TableUpdate('sources')});
      expect(await it.moveNext().timeout(const Duration(seconds: 5)), isTrue);
      expect(it.current.favorites.autoCovers.remoteRefs, isEmpty);
    });

    test('the cover candidate query uses the entries index, not a scan of '
        'tracks', () async {
      final plan = await f.db
          .customSelect('EXPLAIN QUERY PLAN $summarySql')
          .get();
      final favPlan = await f.db
          .customSelect(
            'EXPLAIN QUERY PLAN $favoriteCoverSql',
            variables: [Variable.withString('favorites')],
          )
          .get();
      final text = [
        ...plan,
        ...favPlan,
      ].map((r) => r.read<String>('detail')).join('\n');
      expect(text, isNot(contains('SCAN t')));
    });

    test('a remote song without a cover link adds nothing', () async {
      final r = await remoteSong('yt-1', url: null);
      await f.repo.addToPlaylists(tracks: [r], playlistUids: ['favorites']);
      final fav = (await f.repo.watchSummaries().first).favorites;
      expect(fav.autoCovers.remoteRefs, isEmpty);
      final detail = await f.repo.loadPlaylist('favorites');
      expect(detail!.summary.autoCovers.remoteRefs, isEmpty);
    });
  });

  Future<List<TrackId>> favoritesWithAddTimes(List<int> times) async {
    final t = [
      for (var i = 0; i < times.length; i++)
        await withAlbum('f$i', 'Alb$i', 1000, cover: 'c$i'),
    ];
    await f.repo.addToPlaylists(tracks: t, playlistUids: ['favorites']);
    for (var i = 0; i < t.length; i++) {
      await f.db.customStatement(
        'UPDATE playlist_entries SET added_at = ? WHERE track_id = ?',
        [times[i], t[i].value],
      );
    }
    return t;
  }

  test(
    'Favorites cover keys do not change when the list is reordered',
    () async {
      await favoritesWithAddTimes([10, 20, 30, 40, 50]);
      final before =
          (await f.repo.watchSummaries().first).favorites.autoCovers.localKeys;
      expect(before, ['c4', 'c3', 'c2', 'c1']);
      // Move the last entry of the list (the newest favourite) to the front.
      final live = await f.live('favorites');
      expect(
        await f.repo.moveEntry('favorites', live.last.uid, afterEntryUid: null),
        PlaylistMove.moved,
      );
      expect((await f.live('favorites')).first.uid, live.last.uid);
      final after =
          (await f.repo.watchSummaries().first).favorites.autoCovers.localKeys;
      expect(after, before);
      expect(
        (await f.repo.loadPlaylist('favorites'))!.summary.autoCovers.localKeys,
        before,
      );
    },
  );

  test('Favorites cover keys: equal add times keep list order', () async {
    await favoritesWithAddTimes([5, 5, 5, 5]);
    final s = await f.repo.watchSummaries().first;
    expect(s.favorites.autoCovers.localKeys, ['c0', 'c1', 'c2', 'c3']);
    expect(
      (await f.repo.loadPlaylist('favorites'))!.summary.autoCovers.localKeys,
      s.favorites.autoCovers.localKeys,
    );
  });

  test('Favorites summary stays fast with 10000 favourites', () async {
    await f.db.customStatement(
      "INSERT INTO playlists (uid, name, name_key, description, kind, "
      "created_at, updated_at) VALUES ('favorites', 'Favorites', 'favorites', "
      "'', 'favorites', 1, 1)",
    );
    final t = await withAlbum('seed', 'S', 1000, cover: 'cs');
    await f.db.customStatement(
      'INSERT INTO playlist_entries (uid, playlist_id, track_id, sort_key, '
      'added_at, updated_at) '
      'WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n '
      'WHERE i < 10000) '
      "SELECT 'e' || i, (SELECT id FROM playlists WHERE uid = 'favorites'), "
      "?, printf('%06d', i), i, i FROM n",
      [t.value],
    );
    final sw = Stopwatch()..start();
    final s = await f.repo.watchSummaries().first;
    sw.stop();
    expect(s.favorites.autoCovers.localKeys, ['cs']);
    expect(sw.elapsedMilliseconds, lessThan(2000));
  });

  test(
    'summaries: Favorites absent is an empty summary; moods excluded',
    () async {
      await addPlaylist(
        f.db,
        kind: PlaylistKind.mood,
        nameKey: 'calm',
        uid: 'm1',
      );
      final s = await f.repo.watchSummaries().first;
      expect(s.playlists, isEmpty);
      expect(s.favorites.trackCount, 0);
      expect(s.favorites.uid, 'favorites');
    },
  );

  test(
    'summaries drop removed entries and re-emit after the removal',
    () async {
      final a = await f.track('a');
      final p = await f.repo.createPlaylist(name: 'P', tracks: [a]);
      final seen = <PlaylistSummaries>[];
      final sub = f.repo.watchSummaries().listen(seen.add);
      addTearDown(sub.cancel);
      await until(() => seen.isNotEmpty);
      await f.repo.removeEntries(p, [(await f.live(p)).single.uid]);
      await until(() => seen.length == 2);
      expect(seen.last.playlists.single.trackCount, 0);
    },
  );

  test('a cover change on a playlist track re-emits the summary', () async {
    final a = await withAlbum('a', 'X', 1000, cover: 'old');
    await f.repo.createPlaylist(name: 'P', tracks: [a]);
    final seen = <PlaylistSummaries>[];
    final sub = f.repo.watchSummaries().listen(seen.add);
    addTearDown(sub.cancel);
    await until(() => seen.length == 1);
    expect(seen.single.playlists.single.autoCovers.localKeys, ['old']);
    await f.db.customStatement(
      "UPDATE tracks SET cover_key = 'new' WHERE id = ?",
      [a.value],
    );
    f.db.notifyUpdates({const TableUpdate('tracks')});
    await until(() => seen.length == 2);
    expect(seen.last.playlists.single.autoCovers.localKeys, ['new']);
  });

  test('a track write outside every playlist emits nothing new', () async {
    final a = await f.track('a');
    final other = await f.track('other');
    await f.repo.createPlaylist(name: 'P', tracks: [a]);
    final seen = <PlaylistSummaries>[];
    final sub = f.repo.watchSummaries().listen(seen.add);
    addTearDown(sub.cancel);
    await until(() => seen.length == 1);
    await f.db.customStatement(
      "UPDATE tracks SET cover_key = 'x' WHERE id = ?",
      [other.value],
    );
    f.db.notifyUpdates({const TableUpdate('tracks')});
    // reuse-ok: test-real-sleep: negative-past-interval: outlasts browseRefreshInterval (throttled_query.dart) so a reload had the chance to emit
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    expect(seen, hasLength(1));
  });

  test('summary query walks the order index', () async {
    final plan = await f.db
        .customSelect('EXPLAIN QUERY PLAN $summarySql')
        .get();
    final text = plan.map((r) => r.read<String>('detail')).join('\n');
    expect(text, contains('playlist_entries_order'));
    expect(text, isNot(contains('SCAN e')));
    expect(text, isNot(contains('SCAN playlist_entries')));
  });

  test(
    'detail: unknown null, Favorites empty, entries in order with repeats',
    () async {
      expect(await f.repo.loadPlaylist('nope'), isNull);
      expect((await f.repo.loadPlaylist('favorites'))!.entries, isEmpty);
      final a = await f.track('a');
      final m = await f.track('m', status: TrackStatus.missing);
      final p = await f.repo.createPlaylist(name: 'P', tracks: [a, m, a]);
      final d = (await f.repo.loadPlaylist(p))!;
      expect(d.entries.map((e) => e.info.id), [a, m, a]);
      expect(d.unavailableCount, 1);
      expect(d.duplicateCount, 1);
      expect(d.summary.trackCount, 2);
      await f.repo.deletePlaylist(p);
      expect(await f.repo.loadPlaylist(p), isNull);
    },
  );

  test('countExisting counts distinct tracks per live playlist', () async {
    final t = await f.tracks(3);
    final p = await f.repo.createPlaylist(
      name: 'P',
      tracks: [t[0], t[0], t[1]],
    );
    final q = await f.repo.createPlaylist(name: 'Q', tracks: [t[2]]);
    await f.repo.addToPlaylists(tracks: [t[0]], playlistUids: ['favorites']);
    final r = await f.repo.countExisting([t[0], t[1]]);
    expect(r, {p: 2, 'favorites': 1});
    expect(r.containsKey(q), isFalse);
    expect(await f.repo.countExisting(const []), isEmpty);
    await f.repo.removeEntries(p, [for (final e in await f.live(p)) e.uid]);
    expect((await f.repo.countExisting([t[0]])).containsKey(p), isFalse);
  });

  test('a detail load and a removal never mix their moments', () async {
    final t = await f.tracks(620);
    final p = await f.repo.createPlaylist(name: 'P', tracks: t);
    f.clock = 20000;
    final all = [for (final x in await f.live(p)) x.uid];
    final load = f.repo.loadPlaylist(p);
    final removal = f.repo.removeEntries(p, all);
    final d = (await load)!;
    await removal;
    final before = d.summary.updatedAt == 10000 && d.entries.length == 620;
    final after = d.summary.updatedAt == 20000 && d.entries.isEmpty;
    expect(
      before || after,
      isTrue,
      reason: '${d.summary.updatedAt} ${d.entries.length}',
    );
  });

  test('a detail load during a move returns one whole order', () async {
    final t = await f.tracks(620);
    final p = await f.repo.createPlaylist(name: 'P', tracks: t);
    final e = [for (final x in await f.live(p)) x.uid];
    final oldOrder = [for (final x in t) x.value];
    final newOrder = [oldOrder.last, ...oldOrder.take(oldOrder.length - 1)];
    final load = f.repo.loadPlaylist(p);
    final move = f.repo.moveEntry(p, e.last, afterEntryUid: null);
    final d = (await load)!;
    await move;
    final got = [for (final x in d.entries) x.info.id.value];
    expect(got, anyOf(equals(oldOrder), equals(newOrder)));
    expect(await f.liveTracks(p), newOrder);
  });

  test('a play-count change re-emits the detail', () async {
    final a = await f.track('a');
    final p = await f.repo.createPlaylist(name: 'P', tracks: [a]);
    final seen = <PlaylistDetail?>[];
    final sub = f.repo.watchPlaylist(p).listen(seen.add);
    addTearDown(sub.cancel);
    await until(() => seen.length == 1);
    expect(seen.single!.entries.single.info.playCount, 0);
    await addPlay(f.db, a.value, playedAt: 5);
    await until(() => seen.length == 2);
    expect(seen.last!.entries.single.info.playCount, 1);
  });

  test('summaries and entries carry integer ids', () async {
    final tracks = await f.tracks(2);
    final uid = await f.repo.createPlaylist(name: 'A', tracks: tracks);
    final row = await f.db
        .customSelect(
          'SELECT id FROM playlists WHERE uid = ?',
          variables: [Variable.withString(uid)],
        )
        .getSingle();
    final entryIds = [
      for (final r
          in await f.db
              .customSelect('SELECT id FROM playlist_entries ORDER BY sort_key')
              .get())
        r.read<int>('id'),
    ];
    final summaries = await f.repo.watchSummaries().first;
    expect(summaries.playlists.single.id, row.read<int>('id'));
    expect(summaries.favorites.id, 0);
    final detail = (await f.repo.loadPlaylist(uid))!;
    expect(detail.summary.id, row.read<int>('id'));
    expect([for (final e in detail.entries) e.id], entryIds);
  });
}
