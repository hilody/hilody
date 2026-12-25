import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/browse/album_artist_queries.dart';
import 'package:hilody/src/library/data/browse/genre_language_queries.dart';
import 'package:hilody/src/library/domain/browse/browse_items.dart';
import 'package:hilody/src/library/domain/browse/song_scope.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/library/data/browse/detail_queries.dart';
import 'package:hilody/src/media/domain/remote_covers.dart';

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
    String? displayArtist,
    String? genre,
    List<String> composers = const [],
    String? language,
    bool detected = false,
    int? year,
    int? trackNo,
    int? durationMs,
    String? cover,
    int addedAt = 1000,
    String status = TrackStatus.present,
  }) => addLibraryTrack(
    db,
    source: src,
    locator: locator,
    artists: artists,
    album: album,
    albumArtist: albumArtist,
    albumDisplayArtist: displayArtist,
    genre: genre,
    composers: composers,
    language: language,
    languageDetected: detected,
    year: year,
    trackNo: trackNo,
    durationMs: durationMs,
    coverKey: cover,
    addedAt: addedAt,
    status: status,
  );

  group('online covers', () {
    late int plugin;
    setUp(() async {
      plugin = await addSource(db, kind: 'plugin', root: 'install');
      await db.customStatement(
        "UPDATE sources SET account = 'listener' WHERE id = ?",
        [plugin],
      );
    });

    Future<void> online(
      String locator,
      String url, {
      int year = 2020,
      String album = 'After Hours',
      bool visible = true,
    }) async {
      final id = await addLibraryTrack(
        db,
        source: plugin,
        locator: locator,
        album: album,
        artists: ['The Weeknd'],
        year: year,
      );
      await db.customStatement(
        "UPDATE tracks SET status = 'remote', in_library = ?, cover_url = ? WHERE id = ?",
        [visible ? 1 : 0, url, id],
      );
    }

    test(
      'an artist page album with a release type keeps its online cover',
      () async {
        await online('only', 'https://art/only');
        await db.customStatement("UPDATE tracks SET release_type = 'single'");
        final single = (await artistAlbums(
          db,
          ArtistKey('the weeknd'),
        )).singles.single;
        expect(single.releaseType, 'single');
        expect(single.remoteCover?.itemId, 'only');
      },
    );

    test('Home artist cards omit online covers', () async {
      await online('only', 'https://art/only');
      final artist = (await artistSummaries(db)).single;
      expect(artist.remoteCover?.itemId, 'only');
      final card = (await artistCardsFor(db, [artist.key])).single;
      expect(card.coverKey, isNull);
      expect(card.remoteCover, isNull);
      final searched = (await artistCardsFor(db, [
        artist.key,
      ], remoteCovers: true)).single;
      expect(searched.remoteCover?.itemId, 'only');
    });

    test('album and artist skip covers from a missing plugin source', () async {
      await online('missing', 'https://art/a', year: 2024);
      await db.customStatement("UPDATE sources SET root = NULL WHERE id = ?", [
        plugin,
      ]);
      plugin = await addSource(db, kind: 'plugin', root: 'other');
      await online('usable', 'https://art/b');
      final album = (await albumSummaries(db)).single;
      final artist = (await artistSummaries(db)).single;
      for (final cover in [album.remoteCover, artist.remoteCover]) {
        expect(cover?.itemId, 'usable');
        expect(cover?.installId, 'other');
      }
    });

    test('album minimum URL keeps its track identity and artist uses newest visible own cover', () async {
      await online('first', 'https://art/ab');
      await online('second', 'https://art/a');
      await online('new', 'https://art/z', album: 'Dawn FM', year: 2022);
      await online('hidden', 'https://art/0', year: 2024, visible: false);
      final album = (await albumSummaries(db))
          .firstWhere((a) => a.title == 'After Hours');
      expect(album.coverKey, isNull);
      expect(album.coverUrl, 'https://art/a');
      expect(
        album.remoteCover,
        const RemoteCoverRef(
          installId: 'install',
          account: 'listener',
          kind: RemoteCoverKind.track,
          itemId: 'second',
          url: 'https://art/a',
        ),
      );
      expect(await albumSummariesFor(db, [album.key]), [album]);
      final artist = (await artistSummaries(db)).single;
      expect(artist.coverUrl, 'https://art/z');
      expect(artist.remoteCover?.itemId, 'new');
      expect(await artistSummariesFor(db, [artist.key]), [artist]);
    });

    test(
      'mixed album and artist keep a local key even for an older track',
      () async {
        await online('first', 'https://art/a');
        await add(
          'local',
          artists: ['The Weeknd'],
          album: 'After Hours',
          cover: 'local-key',
          year: 2019,
        );
        final album = (await albumSummaries(db)).single;
        final artist = (await artistSummaries(db)).single;
        expect(album.coverKey, 'local-key');
        expect(album.remoteCover, isNull);
        expect(artist.coverKey, 'local-key');
        expect(artist.remoteCover, isNull);
      },
    );
  });

  group('albums', () {
    test('maxTrackNo is the largest track number of the album', () async {
      await add('1.flac', album: 'Short', artists: ['A'], trackNo: 1);
      await add('2.flac', album: 'Short', artists: ['A'], trackNo: 201);
      await add('3.flac', album: 'Short', artists: ['A'], trackNo: 2);
      await add('4.flac', album: 'Plain', artists: ['B'], trackNo: 7);
      await add('5.flac', album: 'Bare', artists: ['C']);
      final byTitle = {for (final a in await albumSummaries(db)) a.title: a};
      expect(byTitle['Short']!.maxTrackNo, 201);
      expect(byTitle['Plain']!.maxTrackNo, 7);
      // No track has a number: null, not 0.
      expect(byTitle['Bare']!.maxTrackNo, isNull);
    });

    test('aggregate, ordered by stored sort key', () async {
      await add(
        '1.flac',
        album: 'Zulu',
        artists: ['A'],
        year: 2001,
        durationMs: 100,
        cover: 'c1',
        addedAt: 5,
      );
      await add(
        '2.flac',
        album: 'Zulu',
        artists: ['A'],
        year: 2003,
        durationMs: 50,
        addedAt: 9,
      );
      await add('3.flac', album: 'Đảo', artists: ['B']);
      final list = await albumSummaries(db);
      expect(list.map((a) => a.title), ['Đảo', 'Zulu']);
      final zulu = list.last;
      expect(zulu.trackCount, 2);
      expect(zulu.year, 2003);
      expect(zulu.durationMs, 150);
      expect(zulu.coverKey, 'c1');
      expect(zulu.addedAt, 9);
      expect(zulu.key, AlbumKey('a', 'zulu').encode());
    });

    test('a track without an album tag is not listed', () async {
      await add('1.flac', artists: ['A']);
      expect(await albumSummaries(db), isEmpty);
    });

    test('VA album has isVa = true and artist = null (M9)', () async {
      await add(
        'va/1.flac',
        album: 'Top Hits',
        albumArtist: 'Various Artists',
        artists: ['Singer A'],
      );
      await add(
        'solo/1.flac',
        album: 'Solo',
        albumArtist: 'Singer A',
        artists: ['Singer A'],
      );
      final byTitle = {for (final a in await albumSummaries(db)) a.title: a};
      expect(byTitle['Top Hits']!.isVa, isTrue);
      expect(byTitle['Top Hits']!.artist, isNull);
      expect(byTitle['Solo']!.isVa, isFalse);
      expect(byTitle['Solo']!.artist, 'Singer A');
    });

    test(
      'display artist: display tag, album artist, then first artist',
      () async {
        await add(
          '1.flac',
          album: 'One',
          albumArtist: 'AA',
          displayArtist: 'AA & Co',
        );
        await add('2.flac', album: 'Two', albumArtist: 'AA');
        // No album artist: grouped by the first track artist; the lowest track
        // id decides, whatever the other tracks list.
        await add('3.flac', album: 'Three', artists: ['First', 'Second']);
        await add('4.flac', album: 'Three', artists: ['First', 'Other']);
        await add('5.flac', album: 'Four');
        final byTitle = {for (final a in await albumSummaries(db)) a.title: a};
        expect(byTitle['One']!.artist, 'AA & Co');
        expect(byTitle['Two']!.artist, 'AA');
        expect(byTitle['Three']!.artist, 'First');
        expect(byTitle['Four']!.artist, isNull);
      },
    );

    test('hidden tracks do not count', () async {
      await add('1.flac', album: 'X', artists: ['A']);
      await add(
        '2.flac',
        album: 'X',
        artists: ['A'],
        status: TrackStatus.hidden,
      );
      expect((await albumSummaries(db)).single.trackCount, 1);
    });
  });

  group('artists', () {
    test('a multi-artist track counts once for each artist', () async {
      await add('1.flac', artists: ['Vũ', 'Mia'], durationMs: 10);
      await add('2.flac', artists: ['Mia'], durationMs: 5);
      final by = {for (final a in await artistSummaries(db)) a.name: a};
      expect(by['Vũ']!.trackCount, 1);
      expect(by['Mia']!.trackCount, 2);
      expect(by['Mia']!.durationMs, 15);
      expect(by['Mia']!.key, ArtistKey('mia').encode());
    });

    test('album count and photo come from own albums only', () async {
      // Own albums of "mia" (album artist = mia).
      await add(
        '1.flac',
        artists: ['Mia'],
        album: 'Old',
        year: 2001,
        cover: 'old',
      );
      await add(
        '2.flac',
        artists: ['Mia'],
        album: 'New',
        year: 2020,
        cover: 'new',
      );
      await add('3.flac', artists: ['Mia'], album: 'Newest', year: 2022);
      // Appears on someone else's album: not an own album, not the photo.
      await add(
        '4.flac',
        artists: ['Mia', 'Zed'],
        album: 'Duet',
        albumArtist: 'Zed',
        year: 2030,
        cover: 'duet',
      );
      final by = {for (final a in await artistSummaries(db)) a.name: a};
      expect(by['Mia']!.albumCount, 3);
      // Newest album that has a cover; "Newest" has none.
      expect(by['Mia']!.coverKey, 'new');
      expect(by['Zed']!.albumCount, 1);
      expect(by['Zed']!.coverKey, 'duet');
    });

    test(
      'a single-owner album keeps its key and counts for its artist',
      () async {
        await add(
          '1.flac',
          artists: ['Mia'],
          album: 'Solo',
          albumArtist: 'Mia',
        );
        await add(
          '2.flac',
          artists: ['Mia'],
          album: 'Solo',
          albumArtist: 'Mia',
        );
        final album = (await albumSummaries(db)).single;
        expect(album.key, AlbumKey('mia', 'solo').encode());
        expect(album.trackCount, 2);
        final owners = await artistSummaries(db, role: ArtistRole.albumArtist);
        expect(owners.single.key, ArtistKey('mia').encode());
        expect(owners.single.albumCount, 1);
        expect(owners.single.trackCount, 2);
      },
    );

    test('an artist without own albums has none and no photo', () async {
      await add('1.flac', artists: ['Solo'], cover: 'x');
      final solo = (await artistSummaries(db)).single;
      expect(solo.albumCount, 0);
      expect(solo.coverKey, isNull);
    });
  });

  test('a multi-owner album is listed once with all its tracks', () async {
    await add(
      '1.flac',
      artists: ['Cat'],
      album: 'Duet',
      albumArtist: 'Ann; Bob',
    );
    await add(
      '2.flac',
      artists: ['Cat'],
      album: 'Duet',
      albumArtist: 'Ann; Bob',
    );
    final albums = await albumSummaries(db);
    expect(albums, hasLength(1));
    expect(albums.single.trackCount, 2);
    expect(albums.single.key, AlbumKey('ann; bob', 'duet').encode());
  });

  test('genres: grouped by key, tracks without genre absent', () async {
    await add('1.flac', genre: 'Pop');
    await add('2.flac', genre: 'pop');
    await add('3.flac', genre: 'Đồng quê');
    await add('4.flac');
    final list = await genreSummaries(db);
    // The query orders by key; the list provider sorts by name.
    expect(list.map((g) => g.key), ['pop', 'đồng quê']);
    expect(list.first.trackCount, 2);
  });

  test('genres: a track with two genres counts once in each', () async {
    await add('1.flac', genre: 'Rock; Pop');
    await add('2.flac', genre: 'Pop');
    await add('3.flac', genre: 'Rock', status: TrackStatus.missing);
    await add('4.flac', genre: 'Rock');
    final by = {for (final g in await genreSummaries(db)) g.key: g};
    expect(by['rock']!.trackCount, 2);
    expect(by['pop']!.trackCount, 2);
    expect(by['rock']!.name, 'Rock');
  });

  test('genres: hidden and duplicate-hidden tracks are not counted', () async {
    final a = await add('1.flac', genre: 'Jazz');
    await add('2.flac', genre: 'Jazz');
    await db.customStatement('UPDATE tracks SET dup_hidden = 1 WHERE id = $a');
    expect((await genreSummaries(db)).single.trackCount, 1);
  });

  group('composers', () {
    test('role composer groups track_composers, artists unchanged', () async {
      await add('1.flac', artists: ['A'], composers: ['Bach', 'Liszt']);
      await add('2.flac', artists: ['A'], composers: ['Bach']);
      await add('3.flac', artists: ['B']);
      final list = await artistSummaries(db, role: ArtistRole.composer);
      final by = {for (final c in list) c.key: c};
      expect(by.length, 2);
      final bach = by[ArtistKey('bach').encode()]!;
      expect((bach.name, bach.trackCount), ('Bach', 2));
      expect(by[ArtistKey('liszt').encode()]!.trackCount, 1);
      expect((await artistSummaries(db)).length, 2);
    });

    test('scope and hidden tracks narrow the counts', () async {
      await add('1.flac', artists: ['A'], composers: ['Bach']);
      await add('2.flac', artists: ['B'], composers: ['Bach']);
      await add(
        '3.flac',
        artists: ['A'],
        composers: ['Bach'],
        status: TrackStatus.missing,
      );
      final all = await artistSummaries(db, role: ArtistRole.composer);
      expect(all.single.trackCount, 2);
      final ofA = await artistSummaries(
        db,
        role: ArtistRole.composer,
        scope: SongScope.artist(ArtistKey('a')),
      );
      expect(ofA.single.trackCount, 1);
    });
  });

  test('languages: unknown group has a null code', () async {
    await add('1.flac', language: 'vi', detected: true);
    await add('2.flac', language: 'vie');
    await add('3.flac', language: 'en', detected: true);
    await add('4.flac');
    await add('5.flac', language: 'und');
    final by = {for (final l in await languageSummaries(db)) l.code: l};
    expect(by['vie']!.trackCount, 2);
    expect(by['eng']!.trackCount, 1);
    expect(by[null]!.trackCount, 2);
  });
}
