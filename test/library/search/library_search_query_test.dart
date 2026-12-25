import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/library/data/search/library_search_query.dart';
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
      for (final q in ['dung lam', 'ĐỪNG', 'đừng làm']) {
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
      expect((await songs('love')).toSet(), {shown, online});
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
  });
}
