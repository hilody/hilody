import 'package:drift/drift.dart';

import '../../../database/app_database.dart';
import '../../../database/fts_query.dart';
import '../../../database/track_visibility.dart';
import '../../../media/domain/library_keys.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/search/library_search.dart';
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
    if (match == null) return const [];
    bool dropped() => stillWanted != null && !stillWanted();

    if (dropped()) return null;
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

  Future<List<int>> _ids(LibrarySearchSql q) async => [
    for (final r in await _rows(q)) r.read<int>('id'),
  ];

  Future<List<QueryRow>> _rows(LibrarySearchSql q) =>
      _db.customSelect(q.sql, variables: q.vars, readsFrom: {_db.tracks}).get();
}
