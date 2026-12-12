import '../../../database/database.dart';
import '../../domain/browse/browse_items.dart';

/// SQL of [genreSummaries]; shared with the plan test.
///
/// `CROSS JOIN` pins the order: `track_genres` (WITHOUT ROWID, primary key
/// `(genre_key, track_id)` holding the name) is scanned once in key order, so
/// no sort or temp tree is needed, and visibility is probed in the partial
/// covering index `tracks_visible`, so no `tracks` row is read.
final String genreSummariesSql =
    'SELECT g.genre_key AS key, MIN(g.genre_name) AS name, '
    'COUNT(*) AS tracks '
    'FROM track_genres g CROSS JOIN tracks t ON t.id = g.track_id '
    "WHERE ${visibleTrackWhere('t')} "
    'GROUP BY g.genre_key ORDER BY g.genre_key';

/// Genres of visible tracks, from `track_genres` (a track in several genres
/// counts once in each), ordered by key; the caller sorts by name. [key] is
/// `track_genres.genre_key` (what `SongScope.genre` takes).
Future<List<GenreSummary>> genreSummaries(AppDatabase db) async {
  final rows = await db
      .customSelect(genreSummariesSql, readsFrom: {db.tracks, db.trackGenres})
      .get();
  return [
    for (final r in rows)
      GenreSummary(
        key: r.read<String>('key'),
        name: r.read<String>('name'),
        trackCount: r.read<int>('tracks'),
      ),
  ];
}

/// The grouping read of [languageSummaries]. `+` hides `tracks_language`:
/// walking that index reads every wide row in language order; the visible rows
/// by rowid plus a temp b-tree is cheaper.
final String languageSummariesSql =
    'SELECT t.language AS code, COUNT(*) AS tracks '
    "FROM tracks t WHERE ${visibleTrackWhere('t')} GROUP BY +t.language";

/// Languages of visible tracks; the group of tracks without a language has a
/// null code. Unordered: the caller orders (unknown last).
Future<List<LanguageSummary>> languageSummaries(AppDatabase db) async {
  final rows = await db
      .customSelect(languageSummariesSql, readsFrom: {db.tracks})
      .get();
  return [
    for (final r in rows)
      LanguageSummary(
        code: r.readNullable<String>('code'),
        trackCount: r.read<int>('tracks'),
      ),
  ];
}
