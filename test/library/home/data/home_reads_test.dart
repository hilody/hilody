import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/browse/album_artist_queries.dart';
import 'package:hilody/src/library/data/home/home_repository.dart';
import 'package:hilody/src/library/domain/home/home_limits.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/track_id.dart';

import '../../../database/support/test_db.dart';
import 'home_fixture.dart';

List<int> _v(List<TrackId> ids) => [for (final i in ids) i.value];

void main() {
  late AppDatabase db;
  late HomeRepository repo;
  late int src;
  late ({int id, String uid}) plugin;
  late ({int id, String uid}) gone;

  setUp(() async {
    db = openTestDb();
    repo = HomeRepository(db);
    src = await addSource(db);
    plugin = await addPluginSource(db, 'install-a');
    gone = await addPluginSource(db, 'install-b', removed: true);
  });
  tearDown(() => db.close());

  group('recent', () {
    test('newest play first, ties by track id, a song once', () async {
      final a = await addLibraryTrack(db, src, 'a');
      final b = await addLibraryTrack(db, src, 'b');
      final c = await addLibraryTrack(db, src, 'c');
      await addPlay(db, a, playedAt: 100);
      await addPlay(db, a, playedAt: 500);
      await addPlay(db, b, playedAt: 300);
      await addPlay(db, c, playedAt: 300);
      expect(_v(await repo.recentTrackIds(20)), [a, c, b]);
    });

    test('limit cuts the list', () async {
      final ids = [
        for (var i = 0; i < 30; i++) await addLibraryTrack(db, src, 't$i'),
      ];
      for (var i = 0; i < ids.length; i++) {
        await addPlay(db, ids[i], playedAt: 1000 + i);
      }
      final got = _v(await repo.recentTrackIds(20));
      expect(got, ids.reversed.take(20).toList());
    });

    test('library songs and remote songs, whatever their plugin', () async {
      final local = await addLibraryTrack(db, src, 'local');
      final online = await addRemoteTrack(db, plugin, 'on');
      final removed = await addRemoteTrack(db, gone, 'off');
      await addPlay(db, local, playedAt: 100);
      await addPlay(db, online, playedAt: 200);
      await addPlay(db, removed, playedAt: 300);
      expect(_v(await repo.recentTrackIds(20)), [removed, online, local]);
    });

    test('missing, hidden and dup_hidden songs are out', () async {
      final ok = await addLibraryTrack(db, src, 'ok');
      final miss = await addLibraryTrack(
        db,
        src,
        'miss',
        status: TrackStatus.missing,
      );
      final hid = await addLibraryTrack(
        db,
        src,
        'hid',
        status: TrackStatus.hidden,
      );
      final dup = await addLibraryTrack(db, src, 'dup', dupHidden: true);
      for (final id in [ok, miss, hid, dup]) {
        await addPlay(db, id, playedAt: 100 + id);
      }
      expect(_v(await repo.recentTrackIds(20)), [ok]);
    });

    test('a gone song never shortens the list below the limit', () async {
      final valid = [
        for (var i = 0; i < 22; i++) await addLibraryTrack(db, src, 'v$i'),
      ];
      for (var i = 0; i < valid.length; i++) {
        await addPlay(db, valid[i], playedAt: 1000 + i);
      }
      // The newest plays belong to songs that are not shown.
      for (var i = 0; i < 10; i++) {
        final m = await addLibraryTrack(
          db,
          src,
          'm$i',
          status: TrackStatus.missing,
        );
        await addPlay(db, m, playedAt: 5000 + i);
      }
      expect((await repo.recentTrackIds(20)).length, 20);
    });

    test('skipped-only and tombstoned-only songs are absent', () async {
      final skipOnly = await addLibraryTrack(db, src, 'skip');
      final skipRemote = await addRemoteTrack(db, plugin, 'skip-remote');
      final dead = await addLibraryTrack(db, src, 'dead');
      final live = await addLibraryTrack(db, src, 'live');
      await addPlay(db, skipOnly, playedAt: 100, skipped: true);
      await addPlay(db, skipRemote, playedAt: 100, skipped: true);
      await addPlay(db, dead, playedAt: 100, deletedAt: 150);
      await addPlay(db, live, playedAt: 100);
      expect(_v(await repo.recentTrackIds(20)), [live]);
    });

    test('the first play of a new plugin song shows at once', () async {
      expect(await repo.recentTrackIds(20), isEmpty);
      final online = await addRemoteTrack(db, plugin, 'fresh');
      await addPlay(db, online, playedAt: 100);
      expect(_v(await repo.recentTrackIds(20)), [online]);
    });
  });

  group('memories', () {
    final start = ms(2025, 10, 20);
    final end = ms(2025, 10, 27);

    test('most plays first, then the later last play, then the id', () async {
      final a = await addLibraryTrack(db, src, 'a');
      final b = await addLibraryTrack(db, src, 'b');
      final c = await addLibraryTrack(db, src, 'c');
      final d = await addLibraryTrack(db, src, 'd');
      await addPlay(db, a, playedAt: start + 10);
      await addPlay(db, b, playedAt: start + 10);
      await addPlay(db, b, playedAt: start + 20);
      await addPlay(db, c, playedAt: start + 30);
      await addPlay(db, d, playedAt: start + 30);
      // b has two plays; c and d tie on count and last play: lower id first;
      // a has the earlier last play.
      expect(_v(await repo.memoryTrackIds(start, end, 20)), [b, c, d, a]);
    });

    test('start is inside the window, end is not', () async {
      final atStart = await addLibraryTrack(db, src, 'start');
      final atEnd = await addLibraryTrack(db, src, 'end');
      final before = await addLibraryTrack(db, src, 'before');
      await addPlay(db, atStart, playedAt: start);
      await addPlay(db, atEnd, playedAt: end);
      await addPlay(db, before, playedAt: start - 1);
      expect(_v(await repo.memoryTrackIds(start, end, 20)), [atStart]);
    });

    test(
      'remote songs count, a remote play outside the window does not',
      () async {
        final inside = await addRemoteTrack(db, plugin, 'in');
        final outside = await addRemoteTrack(db, gone, 'out');
        await addPlay(db, inside, playedAt: start + 5);
        await addPlay(db, outside, playedAt: end + 5);
        expect(_v(await repo.memoryTrackIds(start, end, 20)), [inside]);
      },
    );

    test(
      'skipped plays, tombstoned plays and gone songs are not counted',
      () async {
        final ok = await addLibraryTrack(db, src, 'ok');
        final skip = await addLibraryTrack(db, src, 'skip');
        final skipRemote = await addRemoteTrack(db, plugin, 'skip-remote');
        final dead = await addLibraryTrack(db, src, 'dead');
        final miss = await addLibraryTrack(
          db,
          src,
          'miss',
          status: TrackStatus.missing,
        );
        await addPlay(db, ok, playedAt: start + 1);
        await addPlay(db, skip, playedAt: start + 1, skipped: true);
        await addPlay(db, skipRemote, playedAt: start + 1, skipped: true);
        await addPlay(db, dead, playedAt: start + 1, deletedAt: start + 2);
        await addPlay(db, miss, playedAt: start + 1);
        expect(_v(await repo.memoryTrackIds(start, end, 20)), [ok]);
      },
    );

    test(
      'an excluded local song stays in memories and leaves recent',
      () async {
        final kept = await addLibraryTrack(db, src, 'kept');
        final excluded = await addLibraryTrack(db, src, 'excluded');
        final dupHidden = await addLibraryTrack(db, src, 'dup');
        final hidden = await addLibraryTrack(
          db,
          src,
          'hidden',
          status: TrackStatus.hidden,
        );
        await addPlay(db, hidden, playedAt: start + 4);
        await addPlay(db, kept, playedAt: start + 1);
        await addPlay(db, excluded, playedAt: start + 2);
        await addPlay(db, dupHidden, playedAt: start + 3);
        await db.customStatement(
          'UPDATE tracks SET excluded_at = 1 WHERE id = ?',
          [excluded],
        );
        // A hidden duplicate copy stays out of memories, excluded or not.
        await db.customStatement(
          'UPDATE tracks SET dup_hidden = 1, excluded_at = 1 WHERE id = ?',
          [dupHidden],
        );
        expect(_v(await repo.memoryTrackIds(start, end, 20)), [excluded, kept]);
        expect(_v(await repo.recentTrackIds(20)), [kept]);
      },
    );

    test('a gone song never shortens the list below the limit', () async {
      for (var i = 0; i < 25; i++) {
        final id = await addLibraryTrack(db, src, 'v$i');
        await addPlay(db, id, playedAt: start + i);
      }
      for (var i = 0; i < 10; i++) {
        final id = await addLibraryTrack(
          db,
          src,
          'm$i',
          status: TrackStatus.missing,
        );
        for (var k = 0; k < 3; k++) {
          await addPlay(db, id, playedAt: start + 100 + k);
        }
      }
      expect((await repo.memoryTrackIds(start, end, 20)).length, 20);
    });
  });

  group('added', () {
    test('library only, newest first, ties by id', () async {
      final a = await addLibraryTrack(db, src, 'a', addedAt: 100);
      final b = await addLibraryTrack(db, src, 'b', addedAt: 300);
      final c = await addLibraryTrack(db, src, 'c', addedAt: 300);
      await addRemoteTrack(db, plugin, 'remote', at: 400);
      await addLibraryTrack(db, src, 'x', addedAt: 500, dupHidden: true);
      await addLibraryTrack(
        db,
        src,
        'y',
        addedAt: 600,
        status: TrackStatus.hidden,
      );
      expect(_v(await repo.addedTrackIds(limit: 20)), [c, b, a]);
    });

    test('since is inside, until is outside', () async {
      final a = await addLibraryTrack(db, src, 'a', addedAt: 100);
      final b = await addLibraryTrack(db, src, 'b', addedAt: 200);
      final c = await addLibraryTrack(db, src, 'c', addedAt: 300);
      expect(_v(await repo.addedTrackIds(since: 200, limit: 20)), [c, b]);
      expect(_v(await repo.addedTrackIds(since: 100, until: 300, limit: 20)), [
        b,
        a,
      ]);
      expect(_v(await repo.addedTrackIds(until: 100, limit: 20)), isEmpty);
    });

    test('all with more than the cap returns the newest cap', () async {
      await bulkTracks(db, src, homeSeeAllCap + 20, prefix: 'b');
      final got = await repo.addedTrackIds(limit: homeSeeAllCap);
      expect(got.length, homeSeeAllCap);
      final newest = await db
          .customSelect(
            'SELECT id FROM tracks ORDER BY added_at DESC, id DESC LIMIT '
            '$homeSeeAllCap',
          )
          .get();
      expect(_v(got), [for (final r in newest) r.read<int>('id')]);
    });

    test('newest, bounds and hasTracks of an empty library', () async {
      expect(await repo.newestAddedAt(), isNull);
      expect(await repo.addedBounds(), isNull);
      expect(await repo.hasTracks(), isFalse);
      await addRemoteTrack(db, plugin, 'only-online');
      expect(await repo.hasTracks(), isFalse);
      expect(await repo.newestAddedAt(), isNull);
    });

    test('newest and bounds skip songs the library does not show', () async {
      await addLibraryTrack(db, src, 'a', addedAt: 100);
      await addLibraryTrack(db, src, 'b', addedAt: 300);
      await addLibraryTrack(db, src, 'z', addedAt: 900, dupHidden: true);
      await addRemoteTrack(db, plugin, 'r', at: 950);
      expect(await repo.hasTracks(), isTrue);
      expect(await repo.newestAddedAt(), 300);
      expect(await repo.addedBounds(), (first: 100, last: 300));
    });

    test('days: one probe per day, only library songs', () async {
      await addLibraryTrack(db, src, 'a', addedAt: ms(2026, 10, 5, 0, 0));
      await addLibraryTrack(db, src, 'b', addedAt: ms(2026, 10, 6, 23, 59));
      await addLibraryTrack(
        db,
        src,
        'c',
        addedAt: ms(2026, 10, 8),
        dupHidden: true,
      );
      await addRemoteTrack(db, plugin, 'r', at: ms(2026, 10, 9));
      final days = await repo.addedDays(
        ms(2026, 10, 1, 0),
        ms(2026, 10, 12, 0),
      );
      expect(days, {DateTime(2026, 10, 5), DateTime(2026, 10, 6)});
    });
  });

  group('albums and artists', () {
    Future<int> song(
      String name,
      String album,
      String artist, {
      int? at,
    }) async {
      final id = await addLibraryTrack(
        db,
        src,
        name,
        album: album,
        albumArtist: artist,
        artists: [artist],
      );
      if (at != null) await addPlay(db, id, playedAt: at);
      return id;
    }

    test('ordered by the newest play of a library song', () async {
      await song('a1', 'Alpha', 'Ann', at: 100);
      await song('a2', 'Alpha', 'Ann', at: 500);
      await song('b1', 'Beta', 'Bob', at: 300);
      await song('c1', 'Gamma', 'Cat');
      final albums = await repo.recentAlbumKeys(20);
      expect(albums, [
        AlbumKey('ann', 'alpha').encode(),
        AlbumKey('bob', 'beta').encode(),
      ]);
      expect(await repo.recentArtistKeys(20), [
        ArtistKey('ann').encode(),
        ArtistKey('bob').encode(),
      ]);
    });

    test('the card counts songs that were never played', () async {
      await song('a1', 'Alpha', 'Ann', at: 100);
      await song('a2', 'Alpha', 'Ann');
      await song('a3', 'Alpha', 'Ann');
      final keys = await repo.recentAlbumKeys(20);
      final cards = await repo.albumSummaries(keys);
      expect(cards.single.trackCount, 3);
    });

    test(
      'an online play moves no album or artist, even when both exist',
      () async {
        await song('a1', 'Alpha', 'Ann', at: 100);
        await song('b1', 'Beta', 'Bob', at: 300);
        final online = await addRemoteTrack(
          db,
          plugin,
          'on',
          album: 'Alpha',
          artist: 'Ann',
        );
        await addPlay(db, online, playedAt: 900);
        expect(await repo.recentAlbumKeys(20), [
          AlbumKey('bob', 'beta').encode(),
          AlbumKey('ann', 'alpha').encode(),
        ]);
        expect(await repo.recentArtistKeys(20), [
          ArtistKey('bob').encode(),
          ArtistKey('ann').encode(),
        ]);
      },
    );

    test('an untagged song gives no album, a skip-only one nothing', () async {
      final bare = await addLibraryTrack(db, src, 'bare', artists: ['Zed']);
      await addPlay(db, bare, playedAt: 100);
      final skipped = await song('s1', 'Skip', 'Sam');
      await addPlay(db, skipped, playedAt: 200, skipped: true);
      expect(await repo.recentAlbumKeys(20), isEmpty);
      expect(await repo.recentArtistKeys(20), [ArtistKey('zed').encode()]);
    });

    test(
      'the artist card equals the artists page: name, songs, photo',
      () async {
        await song('a1', 'Alpha', 'Ann', at: 100);
        await song('a2', 'Alpha', 'Ann');
        await song('b1', 'Beta', 'Ann', at: 200);
        // Covers and years decide the photo: the newest album that has one.
        await addLibraryTrack(
          db,
          src,
          'old',
          album: 'Old',
          albumArtist: 'Ann',
          artists: ['Ann'],
          cover: 'cover-old',
          year: 1999,
        );
        await addLibraryTrack(
          db,
          src,
          'new',
          album: 'New',
          albumArtist: 'Ann',
          artists: ['Ann'],
          cover: 'cover-new',
          year: 2021,
        );
        await addLibraryTrack(
          db,
          src,
          'bare',
          album: 'Bare',
          albumArtist: 'Ann',
          artists: ['Ann'],
          year: 2024,
        );
        final key = ArtistKey('ann').encode();
        final card = (await repo.artistSummaries([key])).single;
        final page = (await artistSummaries(db))
            .singleWhere((a) => a.key == key);
        expect(page.coverKey, 'cover-new');
        expect(card.name, page.name);
        expect(card.trackCount, page.trackCount);
        expect(card.coverKey, page.coverKey);
        // What a card does not show is not read.
        expect(card.albumCount, 0);
        expect(card.durationMs, 0);
      },
    );

    test('a card counts only visible songs, as the page does', () async {
      await song('a1', 'Alpha', 'Ann', at: 100);
      await addLibraryTrack(
        db,
        src,
        'gone',
        album: 'Alpha',
        albumArtist: 'Ann',
        artists: ['Ann'],
        status: TrackStatus.hidden,
      );
      await addLibraryTrack(
        db,
        src,
        'dup',
        album: 'Alpha',
        albumArtist: 'Ann',
        artists: ['Ann'],
        dupHidden: true,
      );
      final key = ArtistKey('ann').encode();
      final card = (await repo.artistSummaries([key])).single;
      final page = (await artistSummaries(db)).singleWhere((a) => a.key == key);
      expect(card.trackCount, 1);
      expect(card.trackCount, page.trackCount);
    });

    test('album numbers equal the albums page for the same key', () async {
      await song('a1', 'Alpha', 'Ann', at: 100);
      await song('a2', 'Alpha', 'Ann');
      final key = AlbumKey('ann', 'alpha').encode();
      final card = (await repo.albumSummaries([key])).single;
      final page = (await albumSummaries(db)).singleWhere((a) => a.key == key);
      expect(card, page);
    });

    test('summaries keep the order of the keys and drop a gone key', () async {
      await song('a1', 'Alpha', 'Ann', at: 100);
      await song('b1', 'Beta', 'Bob', at: 200);
      final a = AlbumKey('ann', 'alpha').encode();
      final b = AlbumKey('bob', 'beta').encode();
      final gone = AlbumKey('x', 'y').encode();
      final got = await repo.albumSummaries([b, gone, a, 'not a key']);
      expect([for (final s in got) s.key], [b, a]);
      expect(await repo.albumSummaries(const []), isEmpty);
      expect(await repo.artistSummaries(const []), isEmpty);
    });

    test('songs past the recency window are not looked at', () async {
      await song('old', 'Old album', 'Olly', at: 1);
      // homeRecencyCap newer songs play after it.
      final first = await bulkTracks(db, src, homeRecencyCap, prefix: 'n');
      expect(first, greaterThan(0));
      await bulkPlays(db, 'n', playedBase: 10000);
      expect(await repo.recentAlbumKeys(20), isEmpty);
      expect(await repo.recentArtistKeys(20), isEmpty);
    });

    test('a song just inside the window is still looked at', () async {
      await song('old', 'Old album', 'Olly', at: 1);
      await bulkTracks(db, src, homeRecencyCap - 1, prefix: 'n');
      await bulkPlays(db, 'n', playedBase: 10000);
      expect(await repo.recentAlbumKeys(20), [
        AlbumKey('olly', 'old album').encode(),
      ]);
    });
  });
}
