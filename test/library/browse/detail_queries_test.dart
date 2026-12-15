import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/library/data/browse/album_artist_queries.dart';
import 'package:kanaru/src/library/data/browse/detail_queries.dart';
import 'package:kanaru/src/library/domain/browse/browse_items.dart';
import 'package:kanaru/src/library/domain/browse/detail_data.dart';
import 'package:kanaru/src/library/domain/browse/menu_targets.dart';
import 'package:kanaru/src/library/domain/browse/song_scope.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';

import '../../database/support/test_db.dart';
import 'support/library_fixture.dart';

void main() {
  late AppDatabase db;
  late int src;

  setUp(() async {
    db = openTestDb();
    addTearDown(db.close);
    src = await addSource(db);
  });

  Future<int> add(
    String locator, {
    List<String> artists = const [],
    String? album,
    String? albumArtist,
    String? genre,
    List<String>? genres,
    String? language,
    bool detected = false,
    int? year,
    int? durationMs,
    List<String>? owners,
  }) => addLibraryTrack(
    db,
    source: src,
    locator: locator,
    artists: artists,
    album: album,
    albumArtist: albumArtist,
    owners: owners,
    genre: genre,
    genres: genres,
    language: language,
    languageDetected: detected,
    year: year,
    durationMs: durationMs,
  );

  test(
    'artist albums: own newest first, appears-on from other artists',
    () async {
      await add('1.flac', artists: ['Mia'], album: 'Old', year: 2001);
      await add('2.flac', artists: ['Mia'], album: 'New', year: 2020);
      await add('3.flac', artists: ['Mia'], album: 'Undated');
      await add(
        '4.flac',
        artists: ['Mia', 'Zed'],
        album: 'Duet',
        albumArtist: 'Zed',
        year: 2030,
      );
      await add('5.flac', artists: ['Zed'], album: 'Own of Zed');
      await add(
        '6.flac',
        artists: ['Zed'],
        album: 'Duet',
        albumArtist: 'Zed',
        year: 2030,
      );
      final r = await artistAlbums(db, ArtistKey('mia'));
      expect(r.own.map((a) => a.title), ['New', 'Old', 'Undated']);
      expect(r.appears.map((a) => a.title), ['Duet']);
      // An appears-on album shows its whole size, not the artist's share.
      expect(r.appears.single.trackCount, 2);
      final zed = await artistAlbums(db, ArtistKey('zed'));
      expect(zed.own.map((a) => a.title), ['Duet', 'Own of Zed']);
      expect(zed.appears, isEmpty);
    },
  );

  test(
    'an owner row on a track without an album does not hide appears-on',
    () async {
      await add(
        '1.flac',
        artists: ['Mia', 'Zed'],
        album: 'Duet',
        albumArtist: 'Zed',
      );
      final loose = await add('2.flac', artists: ['Mia']);
      await db.customStatement(
        'INSERT INTO track_album_artists (track_id, artist_key, artist_name, '
        "position) VALUES ($loose, 'mia', 'Mia', 0)",
      );
      final r = await artistAlbums(db, ArtistKey('mia'));
      expect(r.appears.map((a) => a.title), ['Duet']);
    },
  );

  test('the owner name ignores owner rows of hidden tracks', () async {
    await add('1.flac', artists: ['X'], album: 'Duet', albumArtist: 'Ann; Bob');
    final hidden = await add(
      '2.flac',
      artists: ['X'],
      album: 'Duet',
      albumArtist: 'Ann; BOB',
    );
    await db.customStatement(
      "UPDATE tracks SET status = 'hidden' WHERE id = $hidden",
    );
    // "BOB" sorts before "Bob" in a plain MIN; only the visible spelling counts.
    expect(await albumArtistName(db, ArtistKey('bob')), 'Bob');
  });

  test(
    'VA album appears in appears-on, never in own, and has no owner key',
    () async {
      await add(
        'comp/1.flac',
        artists: ['Mia'],
        album: 'Comp',
        albumArtist: 'Various Artists',
      );
      final r = await artistAlbums(db, ArtistKey('mia'));
      expect(r.own, isEmpty);
      expect(r.appears.map((a) => a.title), ['Comp']);
      expect(r.appears.single.isVa, isTrue);
      expect(r.appears.single.artist, isNull);
      expect(
        await albumOwners(db, AlbumKey.decode(r.appears.single.key)!),
        isEmpty,
      );
    },
  );

  test(
    'multi-owner album is in own of both owners, never appears-on',
    () async {
      await add(
        '1.flac',
        artists: ['X'],
        album: 'Duet',
        albumArtist: 'Ann; Bob',
      );
      await add('2.flac', artists: ['Ann'], album: 'Solo');
      for (final k in ['ann', 'bob']) {
        final r = await artistAlbums(db, ArtistKey(k));
        expect(r.own.map((a) => a.title), contains('Duet'), reason: k);
        expect(r.appears.map((a) => a.title), isNot(contains('Duet')));
      }
      expect((await artistAlbums(db, ArtistKey('bob'))).own.length, 1);
      // No page for the joined fake artist.
      final fake = await artistAlbums(db, ArtistKey('ann; bob'));
      expect(fake.own, isEmpty);
      expect(await albumOwners(db, AlbumKey('ann; bob', 'duet')), [
        ArtistRef(ArtistKey('ann'), 'Ann'),
        ArtistRef(ArtistKey('bob'), 'Bob'),
      ]);
      expect(await albumArtistName(db, ArtistKey('bob')), 'Bob');
      final counts = {
        for (final a in await artistSummaries(db, role: ArtistRole.albumArtist))
          a.key: a.albumCount,
      };
      expect(counts[ArtistKey('ann').encode()], 2);
      expect(counts[ArtistKey('bob').encode()], 1);
    },
  );

  test(
    'mixed one-value and two-value tracks stay one album, own only',
    () async {
      // One track spells the owners as one value, another as two.
      await add('1.flac', album: 'Mix', albumArtist: 'A; B', owners: ['A; B']);
      await add(
        '2.flac',
        album: 'Mix',
        albumArtist: 'A; B',
        owners: ['A', 'B'],
      );
      final a = await artistAlbums(db, ArtistKey('a'));
      expect(a.own.map((x) => x.title), ['Mix']);
      expect(a.appears, isEmpty);
      expect((await artistAlbums(db, ArtistKey('a; b'))).own.length, 1);
    },
  );

  test('group shelves: artists by track count, albums newest first', () async {
    await add('1.flac', artists: ['A'], album: 'X', year: 2000, genre: 'Pop');
    await add('2.flac', artists: ['A'], album: 'X', year: 2000, genre: 'Pop');
    await add('3.flac', artists: ['B'], album: 'Y', year: 2010, genre: 'Pop');
    await add('4.flac', artists: ['C'], album: 'Z', genre: 'Rock');
    final s = await groupShelves(db, const SongScope.genre('pop'));
    expect(s.artists.map((a) => (a.name, a.trackCount)), [('A', 2), ('B', 1)]);
    expect(s.albums.map((a) => a.title), ['Y', 'X']);
    // Counts inside the group only.
    expect(s.albums.last.trackCount, 2);
    final rock = await groupShelves(db, const SongScope.genre('rock'));
    expect(rock.albums.single.title, 'Z');
  });

  test('group totals', () async {
    await add(
      '1.flac',
      artists: ['A', 'B'],
      language: 'vi',
      detected: true,
      durationMs: 100,
    );
    await add('2.flac', artists: ['A'], language: 'vi', durationMs: 50);
    await add('3.flac', artists: ['C'], language: 'en', durationMs: 7);
    final t = await groupTotals(db, const SongScope.language('vie'));
    expect((t.tracks, t.durationMs), (2, 150));
    final none = await groupTotals(db, const SongScope.language('xxx'));
    expect((none.tracks, none.durationMs), (0, 0));
    final unknown = await add('4.flac');
    expect(unknown, greaterThan(0));
    expect((await groupTotals(db, const SongScope.language(null))).tracks, 1);
  });

  test('a multi-genre track counts once in a genre scope', () async {
    await add('1.flac', genres: ['Rock', 'Pop'], durationMs: 100);
    await add('2.flac', genres: ['Pop'], durationMs: 50);
    final rock = await groupTotals(db, const SongScope.genre('rock'));
    expect((rock.tracks, rock.durationMs), (1, 100));
    final pop = await groupTotals(db, const SongScope.genre('pop'));
    expect((pop.tracks, pop.durationMs), (2, 150));
  });

  test('GroupShelves compares both lists by element', () {
    AlbumSummary album(String key) => AlbumSummary(
      key: key,
      title: key,
      artist: null,
      year: null,
      trackCount: 1,
      durationMs: 1,
      coverKey: null,
      addedAt: 0,
    );
    GroupShelves shelves(List<AlbumSummary> albums) =>
        GroupShelves(artists: const [], albums: albums);

    expect(
      shelves([album('a'), album('b')]),
      shelves([album('a'), album('b')]),
    );
    expect(
      shelves([album('a'), album('b')]) == shelves([album('a'), album('c')]),
      isFalse,
    );
    expect(shelves([album('a')]) == shelves([album('a'), album('b')]), isFalse);
  });

  test('artistAlbums splits own albums, singles/EPs, and appears-on by release_type', () async {
    final lpId = await add('1.flac', artists: ['Mia'], album: 'LP', year: 2020);
    final singleId = await add(
      '2.flac',
      artists: ['Mia'],
      album: 'Hit',
      year: 2022,
    );
    final epId = await add(
      '3.flac',
      artists: ['Mia'],
      album: 'Mini',
      year: 2021,
    );
    final compId = await add(
      '4.flac',
      artists: ['Mia'],
      album: 'Greatest',
      year: 2023,
    );
    await add(
      '5.flac',
      artists: ['Mia'],
      album: 'VA Comp',
      albumArtist: 'Various Artists',
      year: 2024,
    );
    await db.customStatement(
      "UPDATE tracks SET release_type = 'album' WHERE id = $lpId",
    );
    await db.customStatement(
      "UPDATE tracks SET release_type = 'single' WHERE id = $singleId",
    );
    await db.customStatement(
      "UPDATE tracks SET release_type = 'ep' WHERE id = $epId",
    );
    await db.customStatement(
      "UPDATE tracks SET release_type = 'compilation' WHERE id = $compId",
    );
    final r = await artistAlbums(db, ArtistKey('mia'));
    expect(r.own.map((a) => a.title), ['Greatest', 'LP']);
    expect(r.singles.map((a) => (a.title, a.releaseType)), [
      ('Hit', 'single'),
      ('Mini', 'ep'),
    ]);
    expect(r.appears.map((a) => (a.title, a.isVa)), [('VA Comp', true)]);
  });
}
