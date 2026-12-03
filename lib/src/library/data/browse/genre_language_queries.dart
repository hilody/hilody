import '../../../database/database.dart';
import '../../domain/browse/browse_items.dart';

/// Genres of visible tracks, from `track_genres` (a track in several genres
/// counts once in each), ordered by key; the caller sorts by name. [key] is
/// `track_genres.genre_key` (what `SongScope.genre` takes). `CROSS JOIN` pins
/// the order: `track_genres` is scanned once in key order (no sort, no temp
/// tree) and each `tracks` row is fetched by rowid.
Future<List<GenreSummary>> genreSummaries(AppDatabase db) async {
  final rows = await db
      .customSelect(
        'SELECT g.genre_key AS key, MIN(g.genre_name) AS name, '
        'COUNT(*) AS tracks '
        'FROM track_genres g CROSS JOIN tracks t ON t.id = g.track_id '
        "WHERE ${visibleTrackWhere('t')} "
        'GROUP BY g.genre_key ORDER BY g.genre_key',
        readsFrom: {db.tracks, db.trackGenres},
      )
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

/// Languages of visible tracks; the group of tracks without a language has a
/// null code. Unordered: the caller orders (unknown last).
Future<List<LanguageSummary>> languageSummaries(AppDatabase db) async {
  final rows = await db
      .customSelect(
        'SELECT t.language AS code, COUNT(*) AS tracks '
        "FROM tracks t WHERE ${visibleTrackWhere('t')} GROUP BY t.language",
        readsFrom: {db.tracks},
      )
      .get();
  return [
    for (final r in rows)
      LanguageSummary(
        code: r.readNullable<String>('code'),
        trackCount: r.read<int>('tracks'),
      ),
  ];
}
