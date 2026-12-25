import 'package:drift/drift.dart';

import '../../../database/app_database.dart';
import '../../../database/fts_query.dart';
import '../../../database/track_visibility.dart';
import '../../../media/domain/library_keys.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/browse/browse_items.dart';
import '../../domain/browse/code_point_compare.dart';
import '../../domain/browse/section_keys.dart';
import '../../domain/search/library_search.dart';
import '../browse/album_artist_queries.dart';
import 'track_search_query.dart';

/// The fields a song is searched in (not the composer).
const _songColumns = [
  'title_search',
  'artist_search',
  'album_search',
  'album_artist_search',
  'genre_search',
];

typedef LibrarySearchSql = ({String sql, List<Variable> vars});

/// Visibility of an FTS hit, checked in the small `tracks_visible` index.
/// Never write it as `rowid IN (SELECT ...)`: SQLite then asks the FTS index
/// once per song of the library.
final String _visibleHit =
    'EXISTS (SELECT 1 FROM tracks t INDEXED BY tracks_visible '
    "WHERE t.id = track_search.rowid AND ${visibleTrackWhere('t')})";

/// Ids of visible songs matching [match], unordered up to [limit], or all of
/// them in id order without one. Public, like the other builders here, so a
/// plan test runs `EXPLAIN QUERY PLAN` on the production text.
LibrarySearchSql librarySongIdsQuery(String match, {int? limit}) => (
  sql:
      'SELECT track_search.rowid AS id FROM track_search '
      'WHERE track_search MATCH ? AND $_visibleHit '
      '${limit == null ? 'ORDER BY track_search.rowid' : 'LIMIT ?'}',
  vars: [
    Variable.withString(match),
    if (limit != null) Variable.withInt(limit),
  ],
);

/// Ids of visible songs matching [match], best first.
LibrarySearchSql libraryRankedSongsQuery(String match) => (
  // CROSS JOIN keeps the FTS index outermost.
  sql:
      'SELECT t.id AS id FROM track_search '
      'CROSS JOIN tracks t ON t.id = track_search.rowid '
      "WHERE track_search MATCH ? AND ${visibleTrackWhere('t')} "
      'ORDER BY bm25(track_search, $trackSearchWeights), t.title_sort, t.id',
  vars: [Variable.withString(match)],
);

const _albumKeys =
    't.album_artist_key IS NOT NULL AND t.album_title_key IS NOT NULL';

/// Visible albums with a song matching [match] (title or album artist).
LibrarySearchSql libraryAlbumsQuery(String match) => (
  sql:
      'SELECT t.album_artist_key AS a, t.album_title_key AS b, '
      'MIN(t.album_search) AS name, COUNT(*) AS n FROM track_search '
      'CROSS JOIN tracks t ON t.id = track_search.rowid '
      "WHERE track_search MATCH ? AND ${visibleTrackWhere('t')} "
      'AND $_albumKeys GROUP BY a, b',
  vars: [Variable.withString(match)],
);

/// Online songs matching [match] (album or artist) that
/// [libraryAlbumsQuery] with [albumMatch] does not count: their row has no
/// album artist, so the first artist stands for it. The visibility of an
/// online row is checked in its small index before `tracks` is read.
LibrarySearchSql libraryOnlineAlbumsQuery(String match, String albumMatch) => (
  sql:
      'SELECT t.album_artist_key AS a, t.album_title_key AS b, '
      't.album_search AS name, ta.artist_name AS artist FROM track_search '
      // CROSS JOIN keeps this order: `tracks` is read for online rows only.
      'CROSS JOIN ${onlineLibraryFrom('o')} ON o.id = track_search.rowid '
      'CROSS JOIN tracks t ON t.id = o.id '
      'LEFT JOIN track_artists ta ON ta.track_id = t.id AND ta.position = 0 '
      "WHERE track_search MATCH ? AND ${onlineLibraryWhere('o')} "
      "AND t.album_artist_search IS NULL AND ${visibleTrackWhere('t')} "
      'AND $_albumKeys AND track_search.rowid NOT IN '
      '(SELECT rowid FROM track_search WHERE track_search MATCH ?)',
  vars: [Variable.withString(match), Variable.withString(albumMatch)],
);

/// Artists of the visible songs matching [match]. The column holds every
/// artist of a song, so the caller still checks each name.
LibrarySearchSql libraryArtistsQuery(String match) => (
  sql:
      'SELECT ta.artist_key AS k, MIN(ta.artist_name) AS name, '
      'COUNT(*) AS n FROM track_search '
      'CROSS JOIN track_artists ta ON ta.track_id = track_search.rowid '
      'WHERE track_search MATCH ? AND $_visibleHit GROUP BY ta.artist_key',
  vars: [Variable.withString(match)],
);

// The index takes a run of these letters as one word.
final _unspaced = RegExp(
  r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]',
  unicode: true,
);

/// Whether [folded] has to be matched as substrings, not through the index.
bool _needsSubstring(String folded) => _unspaced.hasMatch(folded);

/// Every word of [words] is somewhere in [columns] of `tracks t`; char(31)
/// keeps a word from matching across two fields.
LibrarySearchSql _contains(List<String> columns, List<String> words) {
  final text = columns
      .map((c) => "coalesce(t.$c, '')")
      .join(' || char(31) || ');
  return (
    sql: words.map((_) => 'instr($text, ?) > 0').join(' AND '),
    vars: [for (final w in words) Variable.withString(w)],
  );
}

final String _visibleSongs =
    'tracks t INDEXED BY tracks_visible WHERE ${visibleTrackWhere('t')}';

/// Ids of visible songs holding [words], those with all of them in the title
/// first.
LibrarySearchSql librarySubstringSongsQuery(List<String> words) {
  final any = _contains(_songColumns, words);
  final title = _contains(['title_search'], words);
  return (
    sql:
        'SELECT t.id AS id FROM $_visibleSongs AND ${any.sql} '
        'ORDER BY (${title.sql}) DESC, t.title_sort, t.id',
    vars: [...any.vars, ...title.vars],
  );
}

const _albumColumns = ['album_search', 'album_artist_search'];

/// [libraryAlbumsQuery] by substring.
LibrarySearchSql librarySubstringAlbumsQuery(List<String> words) {
  final any = _contains(_albumColumns, words);
  return (
    sql:
        'SELECT t.album_artist_key AS a, t.album_title_key AS b, '
        'MIN(t.album_search) AS name, COUNT(*) AS n FROM $_visibleSongs '
        'AND $_albumKeys AND ${any.sql} GROUP BY a, b',
    vars: any.vars,
  );
}

/// [libraryOnlineAlbumsQuery] by substring.
LibrarySearchSql librarySubstringOnlineAlbumsQuery(List<String> words) {
  final either = _contains(['album_search', 'artist_search'], words);
  final counted = _contains(_albumColumns, words);
  return (
    sql:
        'SELECT t.album_artist_key AS a, t.album_title_key AS b, '
        't.album_search AS name, ta.artist_name AS artist '
        'FROM ${onlineLibraryFrom('t')} '
        'LEFT JOIN track_artists ta ON ta.track_id = t.id AND ta.position = 0 '
        'WHERE ${onlineLibraryWhere('t')} AND t.album_artist_search IS NULL '
        "AND ${visibleTrackWhere('t', useIndex: false)} AND $_albumKeys "
        'AND ${either.sql} AND NOT (${counted.sql})',
    vars: [...either.vars, ...counted.vars],
  );
}

/// [libraryArtistsQuery] by substring.
LibrarySearchSql librarySubstringArtistsQuery(List<String> words) {
  final any = _contains(['artist_search'], words);
  return (
    sql:
        'SELECT ta.artist_key AS k, MIN(ta.artist_name) AS name, '
        'COUNT(*) AS n FROM tracks t INDEXED BY tracks_visible '
        'CROSS JOIN track_artists ta ON ta.track_id = t.id '
        "WHERE ${visibleTrackWhere('t')} AND ${any.sql} "
        'GROUP BY ta.artist_key',
    vars: any.vars,
  );
}

/// Splits like the `unicode61` tokenizer of the index.
final _separators = RegExp(r'[^\p{L}\p{N}\p{Co}]+', unicode: true);

Iterable<String> _words(String text) =>
    text.split(_separators).where((w) => w.isNotEmpty);

/// Whether every word of [query] begins a word of [text] (both folded), or
/// with [anywhere] is just somewhere in it.
bool _matches(String text, List<String> query, {required bool anywhere}) {
  if (anywhere) return query.every(text.contains);
  final words = _words(text).toList();
  return query.every((q) => words.any((w) => w.startsWith(q)));
}

typedef _Found = ({String key, String name, int songs});

/// Names whose first word starts like the query first, then more songs, then
/// name, then key.
LibraryKeyMatches _ordered(Iterable<_Found> found, List<String> query) {
  final first = query.firstOrNull ?? '';
  int lead(_Found f) =>
      (_words(f.name).firstOrNull ?? '').startsWith(first) ? 0 : 1;
  final sorted = found.toList()
    ..sort((a, b) {
      var c = lead(a) - lead(b);
      if (c == 0) c = b.songs - a.songs;
      if (c == 0) c = compareSortForms(a.name, b.name);
      return c != 0 ? c : compareCodePoints(a.key, b.key);
    });
  return LibraryKeyMatches([
    for (final f in sorted.take(librarySearchCardLimit)) f.key,
  ], sorted.length);
}

/// [LibrarySearch] over `track_search`.
class LibrarySearchQuery implements LibrarySearch {
  LibrarySearchQuery(this._db, {this.rankLimit = librarySearchRankLimit});

  final AppDatabase _db;
  final int rankLimit;

  @override
  Future<List<TrackId>?> songs(
    String query, {
    bool Function()? stillWanted,
  }) async {
    final folded = capSearchQuery(searchForm(query));
    final match = ftsPrefixQuery(folded, columns: _songColumns);
    final words = _words(folded).toList();
    if (match == null || words.isEmpty) return const [];
    bool dropped() => stillWanted != null && !stillWanted();

    if (dropped()) return null;
    if (_needsSubstring(folded)) {
      final ids = await _ids(librarySubstringSongsQuery(words));
      return dropped() ? null : [for (final id in ids) TrackId(id)];
    }
    final probe = await _ids(librarySongIdsQuery(match, limit: rankLimit + 1));
    if (dropped()) return null;
    if (probe.length <= rankLimit) {
      if (probe.isEmpty) return const [];
      final ranked = await _ids(libraryRankedSongsQuery(match));
      return dropped() ? null : [for (final id in ranked) TrackId(id)];
    }
    // Too many to rank: title matches first, then the rest, both in id order.
    final byTitle = ftsPrefixQuery(folded, columns: ['title_search'])!;
    final titled = await _ids(librarySongIdsQuery(byTitle));
    if (dropped()) return null;
    final all = await _ids(librarySongIdsQuery(match));
    if (dropped()) return null;
    return [
      for (final id in <int>{...titled, ...all}) TrackId(id),
    ];
  }

  @override
  Future<LibraryKeyMatches?> albums(
    String query, {
    bool Function()? stillWanted,
  }) async {
    final folded = capSearchQuery(searchForm(query));
    final match = ftsPrefixQuery(
      folded,
      columns: ['album_search', 'album_artist_search'],
    );
    final words = _words(folded).toList();
    if (match == null || words.isEmpty) return LibraryKeyMatches.empty;
    final anywhere = _needsSubstring(folded);
    bool dropped() => stillWanted != null && !stillWanted();

    if (dropped()) return null;
    final found = <String, _Found>{};
    void count(QueryRow r, int songs) {
      final key = AlbumKey(r.read<String>('a'), r.read<String>('b')).encode();
      final before = found[key];
      found[key] = (
        key: key,
        name: before?.name ?? r.readNullable<String>('name') ?? '',
        songs: (before?.songs ?? 0) + songs,
      );
    }

    final albums = anywhere
        ? librarySubstringAlbumsQuery(words)
        : libraryAlbumsQuery(match);
    for (final r in await _rows(albums)) {
      count(r, r.read<int>('n'));
    }
    if (dropped()) return null;
    final either = ftsPrefixQuery(
      folded,
      columns: ['album_search', 'artist_search'],
    )!;
    final online = anywhere
        ? librarySubstringOnlineAlbumsQuery(words)
        : libraryOnlineAlbumsQuery(either, match);
    for (final r in await _rows(online)) {
      final artist = searchForm(r.readNullable<String>('artist') ?? '');
      final name = r.readNullable<String>('name') ?? '';
      if (_matches('$name $artist', words, anywhere: anywhere)) count(r, 1);
    }
    return dropped() ? null : _ordered(found.values, words);
  }

  @override
  Future<LibraryKeyMatches?> artists(
    String query, {
    bool Function()? stillWanted,
  }) async {
    final folded = capSearchQuery(searchForm(query));
    final match = ftsPrefixQuery(folded, columns: ['artist_search']);
    final words = _words(folded).toList();
    if (match == null || words.isEmpty) return LibraryKeyMatches.empty;
    final anywhere = _needsSubstring(folded);
    bool dropped() => stillWanted != null && !stillWanted();

    if (dropped()) return null;
    final rows = await _rows(
      anywhere
          ? librarySubstringArtistsQuery(words)
          : libraryArtistsQuery(match),
    );
    if (dropped()) return null;
    return _ordered([
      for (final r in rows)
        if (searchForm(r.read<String>('name')) case final name
            when _matches(name, words, anywhere: anywhere))
          (
            key: ArtistKey(r.read<String>('k')).encode(),
            name: name,
            songs: r.read<int>('n'),
          ),
    ], words);
  }

  @override
  Future<List<AlbumSummary>> albumCards(List<String> keys) async =>
      _inOrder(keys, await albumSummariesFor(_db, keys), (a) => a.key);

  @override
  Future<List<ArtistSummary>> artistCards(List<String> keys) async => _inOrder(
    keys,
    await artistCardsFor(_db, keys, remoteCovers: true),
    (a) => a.key,
  );

  List<T> _inOrder<T>(
    List<String> keys,
    List<T> items,
    String Function(T) keyOf,
  ) {
    final byKey = {for (final item in items) keyOf(item): item};
    return [for (final key in keys) ?byKey[key]];
  }

  Future<List<int>> _ids(LibrarySearchSql q) async => [
    for (final r in await _rows(q)) r.read<int>('id'),
  ];

  Future<List<QueryRow>> _rows(LibrarySearchSql q) =>
      _db.customSelect(q.sql, variables: q.vars, readsFrom: {_db.tracks}).get();
}
