import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/library/data/search/library_search_query.dart';
import 'package:hilody/src/library/domain/search/track_search.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/track_id.dart';

import '../../database/support/test_db.dart';

void main() {
  late AppDatabase db;
  late int src;
  late LibrarySearchQuery search;
  var n = 0;

  setUp(() async {
    db = openTestDb();
    src = await addSource(db, root: '/music');
    search = LibrarySearchQuery(db);
  });
  tearDown(() => db.close());

  /// A song as the scanner writes it; [online] writes it as an online card
  /// does (in the Library, no album artist text).
  Future<int> add(
    String title, {
    List<String> artists = const [],
    String? album,
    String? albumArtist,
    String? genre,
    String? composer,
    String status = TrackStatus.present,
    bool online = false,
  }) async {
    final id = await addTrack(
      db,
      src,
      locator: 'l${n++}',
      title: title,
      status: online ? TrackStatus.remote : status,
    );
    final owner = albumArtist ?? (artists.isEmpty ? '' : artists.first);
    final joined = artists.isEmpty ? null : artists.join(', ');
    String? fold(String? s) => s == null ? null : searchForm(s);
    await db.customStatement(
      'UPDATE tracks SET title_search = ?, title_sort = ?, artist = ?, '
      'artist_search = ?, album = ?, album_search = ?, '
      'album_artist_search = ?, album_artist_key = ?, album_title_key = ?, '
      'genre_search = ?, composer_search = ?, in_library = ? WHERE id = ?',
      [
        searchForm(title),
        sortForm(title),
        joined,
        fold(joined),
        album,
        fold(album),
        online ? null : (owner.isEmpty ? null : searchForm(owner)),
        album == null ? null : groupKey(owner),
        fold(album),
        fold(genre),
        fold(composer),
        online ? 1 : 0,
        id,
      ],
    );
    for (var i = 0; i < artists.length; i++) {
      await db.customStatement(
        'INSERT INTO track_artists (track_id, artist_key, artist_name, position) '
        'VALUES (?, ?, ?, ?)',
        [id, groupKey(artists[i]), artists[i], i],
      );
    }
    return id;
  }

  Future<List<int>> songs(String q) async => [
    for (final TrackId id in (await search.songs(q))!) id.value,
  ];

  group('songs', () {
    test('accents, case, đ and decomposed input all match', () async {
      final id = await add('Đừng Làm');
      await add('Other');
      for (final q in ['dung lam', 'ĐỪNG', '\u0111u\u031b\u0300ng la\u0300m']) {
        expect(await songs(q), [id], reason: q);
      }
    });

    test('a word matches the start of a word only', () async {
      final id = await add('Song', artists: ['Vũ Cát Tường']);
      expect(await songs('vu'), [id]);
      expect(await songs('u'), isEmpty);
    });

    test('words may match different fields', () async {
      final id = await add('Yellow', artists: ['Coldplay']);
      expect(await songs('yellow coldplay'), [id]);
    });

    test(
      'album, album artist and genre count, the composer does not',
      () async {
        final id = await add(
          'Song',
          album: 'Parachutes',
          albumArtist: 'Coldplay',
          genre: 'Britpop',
          composer: 'Zimmer',
        );
        for (final q in ['parach', 'coldp', 'britp']) {
          expect(await songs(q), [id], reason: q);
        }
        expect(await songs('zimmer'), isEmpty);
      },
    );

    test('only songs the Library shows, local, cloud or online', () async {
      final shown = await add('Love a');
      final online = await add('Love b', online: true);
      final cloud = await add('Love g');
      final drive = await addSource(db, kind: SourceKind.gdrive, root: 'd');
      await db.customStatement(
        'UPDATE tracks SET source_id = $drive WHERE id = $cloud',
      );
      await add('Love c', status: TrackStatus.hidden);
      await add('Love d', status: TrackStatus.missing);
      final excluded = await add('Love e');
      final duplicate = await add('Love f');
      await db.customStatement(
        'UPDATE tracks SET excluded_at = 1 WHERE id = $excluded',
      );
      await db.customStatement(
        'UPDATE tracks SET dup_hidden = 1 WHERE id = $duplicate',
      );
      expect((await songs('love')).toSet(), {shown, online, cloud});
    });

    test('a few matches are ranked, a title hit first', () async {
      final album = await add('Aaa', album: 'Blue');
      final title = await add('Blue');
      expect(await songs('blue'), [title, album]);
    });

    test('too many to rank: all of them once, title hits first', () async {
      final a = await add('Aaa', album: 'Blue');
      final b = await add('Blue one', album: 'Blue');
      final c = await add('Bbb', album: 'Blue');
      final d = await add('Blue two');
      search = LibrarySearchQuery(db, rankLimit: 2);
      expect(await songs('blue'), [b, d, a, c]);
    });

    test('operators and blank text are harmless', () async {
      await add('Hello');
      for (final q in [
        '"',
        '*',
        'NEAR(',
        'artist:',
        '-',
        '\u0000',
        '?!',
        '  ',
      ]) {
        await expectLater(search.songs(q), completes, reason: q);
      }
      expect(await songs('title_search:hello'), isEmpty);
      expect(await songs('  '), isEmpty);
    });

    test('a dropped read stops and returns null', () async {
      await add('Hello');
      var asked = 0;
      expect(
        await search.songs('hello', stillWanted: () => ++asked < 2),
        isNull,
      );
      expect(asked, 2);
    });
  });

  group('albums and artists', () {
    String album(String owner, String title) =>
        AlbumKey(groupKey(owner), searchForm(title)).encode();
    String artist(String name) => ArtistKey(groupKey(name)).encode();

    test('an album matches by title or album artist, not by song', () async {
      await add('Yellow', album: 'Parachutes', albumArtist: 'Coldplay');
      for (final q in ['parach', 'coldplay', 'coldplay parach']) {
        expect((await search.albums(q))!.keys, [
          album('Coldplay', 'Parachutes'),
        ], reason: q);
      }
      expect((await search.albums('yellow'))!.total, 0);
    });

    test('an online album matches its first artist only', () async {
      for (var i = 0; i < 2; i++) {
        await add(
          'S$i',
          album: 'Hours',
          artists: ['Weeknd', 'Grande'],
          online: true,
        );
      }
      await add('Other', album: 'Dawn', artists: ['Weeknd']);
      await add('Other 2', album: 'Dawn', artists: ['Weeknd']);
      await add('Other 3', album: 'Dawn', artists: ['Weeknd'], online: true);
      final key = album('Weeknd', 'Hours');
      expect((await search.albums('weeknd hours'))!.keys, [key]);
      expect((await search.albums('grande'))!.keys, isEmpty);
      expect((await search.albums('weeknd'))!.total, 2);
    });

    test('an online song is counted once', () async {
      // Two albums, told apart only by the number of songs.
      await add('A', album: 'Blue Zed', online: true, artists: ['X']);
      await add('B', album: 'Blue Zed', online: true, artists: ['X']);
      for (var i = 0; i < 3; i++) {
        await add('C$i', album: 'Blue Ant', albumArtist: 'Y');
      }
      expect((await search.albums('blue'))!.keys, [
        album('Y', 'Blue Ant'),
        album('X', 'Blue Zed'),
      ]);
    });

    test('name prefix first, then songs, name, key', () async {
      await add('1', album: 'The Love', albumArtist: 'a');
      await add('2', album: 'The Love', albumArtist: 'a');
      await add('3', album: 'Love b', albumArtist: 'a');
      await add('4', album: 'Love c', albumArtist: 'a');
      await add('5', album: 'Love c', albumArtist: 'a');
      await add('6', album: 'Love a', albumArtist: 'a');
      expect((await search.albums('love'))!.keys, [
        for (final t in ['Love c', 'Love a', 'Love b', 'The Love'])
          album('a', t),
      ]);
    });

    test('an artist matches by their own name', () async {
      final id = await add('Song', artists: ['Alan Walker', 'Bob Marley']);
      expect((await search.artists('alan'))!.keys, [artist('Alan Walker')]);
      expect((await search.artists('alan walk'))!.total, 1);
      expect((await search.artists('alan marley'))!.keys, isEmpty);
      expect(await songs('alan marley'), [id]);
    });

    test('hidden songs give no album or artist', () async {
      await add(
        'x',
        album: 'Gone',
        artists: ['Ghost'],
        status: TrackStatus.hidden,
      );
      expect((await search.albums('gone'))!.total, 0);
      expect((await search.artists('ghost'))!.total, 0);
    });

    test('a song without an album still gives its artist only', () async {
      await add('x', artists: ['Ann']);
      expect((await search.albums('ann'))!.total, 0);
      expect((await search.artists('ann'))!.total, 1);
    });

    test('words past the cap are dropped', () async {
      final words = [for (var i = 0; i < trackSearchMaxWords; i++) 'w$i'];
      final text = words.join(' ');
      await add(text, album: text, artists: [text]);
      final q = '$text zzz';
      expect(await songs(q), hasLength(1));
      expect((await search.albums(q))!.total, 1);
      expect((await search.artists(q))!.total, 1);
    });

    test('a singer is matched by the start of their name words', () async {
      await add('Duet', artists: ['Alan', 'Malan']);
      expect((await search.artists('alan'))!.keys, [artist('Alan')]);
    });

    test('keys are capped, the total is not', () async {
      for (var i = 0; i < 201; i++) {
        await add('s$i', album: 'Mix $i', albumArtist: 'a');
      }
      final found = (await search.albums('mix'))!;
      expect(found.keys, hasLength(200));
      expect(found.total, 201);
    });

    test('cards follow the order of the keys', () async {
      await add('1', album: 'Aaa', artists: ['Ann']);
      await add('2', album: 'Bbb', artists: ['Ben']);
      final albums = [
        album('Ben', 'Bbb'),
        album('No', 'x'),
        album('Ann', 'Aaa'),
      ];
      expect(
        [for (final a in await search.albumCards(albums)) a.title],
        ['Bbb', 'Aaa'],
      );
      final artists = [artist('Ben'), artist('Ann')];
      expect(
        [for (final a in await search.artistCards(artists)) a.name],
        ['Ben', 'Ann'],
      );
    });

    test('a card may use a photo still on the network', () async {
      final plugin = await addSource(db, kind: 'plugin', root: 'p');
      final id = await add('1', album: 'Aaa', artists: ['Ann'], online: true);
      await db.customStatement(
        'UPDATE tracks SET source_id = ?, cover_url = ? WHERE id = ?',
        [plugin, 'https://art/a', id],
      );
      await db.customStatement(
        'INSERT INTO track_album_artists (track_id, artist_key, artist_name, '
        'position) VALUES (?, ?, ?, 0)',
        [id, groupKey('Ann'), 'Ann'],
      );
      final card = (await search.artistCards([artist('Ann')])).single;
      expect(card.remoteCover, isNotNull);
    });

    test('a dropped read returns null', () async {
      expect(await search.albums('a', stillWanted: () => false), isNull);
      expect(await search.artists('a', stillWanted: () => false), isNull);
    });
  });

  group('Japanese, Chinese and Korean', () {
    test('a word matches anywhere in a field', () async {
      final ja = await add('夜に駆ける');
      final zh = await add('晴天', artists: ['周杰伦'], album: '叶惠美');
      final ko = await add('Butter', artists: ['방탄소년단']);
      expect(await songs('駆ける'), [ja]);
      expect(await songs('杰伦'), [zh]);
      expect(await songs('소년'), [ko]);
      expect(await songs('周 晴'), [zh]);
      expect((await search.artists('杰伦'))!.keys, [
        ArtistKey(groupKey('周杰伦')).encode(),
      ]);
      expect((await search.albums('惠美'))!.total, 1);
    });

    test('an online album, once, through its first artist', () async {
      await add('a', album: '叶惠美', artists: ['周杰伦', '费玉清'], online: true);
      expect((await search.albums('杰伦'))!.total, 1);
      expect((await search.albums('惠美'))!.total, 1);
      expect((await search.albums('玉清'))!.total, 0);
    });

    test('a hidden song is not found', () async {
      await add('晴天', status: TrackStatus.hidden);
      expect(await songs('晴'), isEmpty);
    });

    test('title hits first, then by title', () async {
      final artist = await add('a', artists: ['晴']);
      final late = await add('z晴');
      final early = await add('b晴');
      expect(await songs('晴'), [early, late, artist]);
    });

    test('punctuation only separates words', () async {
      final id = await add('晴天', artists: ['周杰伦'], album: '叶惠美');
      for (final q in ['周杰伦 - 晴天', '周杰伦, 晴天', '『晴天』', "晴天 %_'"]) {
        expect(await songs(q), [id], reason: q);
      }
      expect((await search.artists('『杰伦』'))!.total, 1);
      expect((await search.albums('周杰伦 - 叶惠美'))!.total, 1);
    });

    test('a query without a letter or digit finds nothing', () async {
      await add('⺀', artists: ['⺀'], album: '⺀');
      // A Han radical is a symbol, so it is no word.
      for (final q in ['⺀', '「」、。']) {
        expect(await songs(q), isEmpty, reason: q);
        expect((await search.albums(q))!.total, 0, reason: q);
        expect((await search.artists(q))!.total, 0, reason: q);
      }
    });
  });

  group('plans', () {
    Future<List<String>> plan(LibrarySearchSql q) async => [
      for (final r
          in await db
              .customSelect(
                'EXPLAIN QUERY PLAN ${q.sql}',
                variables: <Variable>[...q.vars],
              )
              .get())
        r.read<String>('detail'),
    ];

    /// The FTS index is scanned once by the words (never looked up per row
    /// id, which shows as `=` in its index string) and `tracks` is never
    /// scanned.
    Future<List<String>> check(LibrarySearchSql q) async {
      final p = await plan(q);
      final fts = p.where((d) => d.contains('track_search VIRTUAL TABLE'));
      expect(fts, isNotEmpty, reason: '$p');
      for (final d in fts) {
        expect(d, contains(RegExp(r'INDEX \d+:M')), reason: '$p');
        expect(d, isNot(contains('=')), reason: '$p');
      }
      expect(
        p.where((d) => RegExp(r'^SCAN (t|o|tracks)\b').hasMatch(d)),
        isEmpty,
        reason: '$p',
      );
      return p;
    }

    test('song ids check visibility in the small index', () async {
      for (final q in [
        librarySongIdsQuery('"a"*', limit: 5),
        librarySongIdsQuery('"a"*'),
      ]) {
        expect((await check(q)).join('\n'), contains('tracks_visible'));
      }
    });

    test('ranked songs', () async {
      await check(libraryRankedSongsQuery('"a"*'));
    });

    test('albums and artists', () async {
      await check(libraryAlbumsQuery('"a"*'));
      final online = await check(libraryOnlineAlbumsQuery('"a"*', '"a"*'));
      final small = online.indexWhere(
        (d) => d.contains('tracks_online_library'),
      );
      final wide = online.indexWhere((d) => d.startsWith('SEARCH t '));
      expect(small, isNonNegative, reason: '$online');
      expect(wide, greaterThan(small), reason: '$online');
      final artists = await check(libraryArtistsQuery('"a"*'));
      expect(artists.join('\n'), contains('tracks_visible'));
    });

    test('substring reads go through the small indexes', () async {
      for (final (q, index) in [
        (librarySubstringSongsQuery(['晴']), 'tracks_visible'),
        (librarySubstringAlbumsQuery(['晴']), 'tracks_visible'),
        (librarySubstringOnlineAlbumsQuery(['晴']), 'tracks_online_library'),
        (librarySubstringArtistsQuery(['晴']), 'tracks_visible'),
      ]) {
        final p = await plan(q);
        expect(p.join('\n'), contains(index));
        expect(p.join('\n'), isNot(contains('track_search')));
      }
    });
  });
}
