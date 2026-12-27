import '../../../database/database.dart';

/// What the library holds, for the scan summary.
class LibraryCounts {
  const LibraryCounts({
    required this.tracks,
    required this.albums,
    required this.artists,
  });

  final int tracks;
  final int albums;
  final int artists;
}

/// SQL select list (no `SELECT`, no trailing comma) of the visible library
/// counts `tracks`, `albums` and `artists`: visible tracks (`lib = 1`), distinct albums
/// (album artist key and album title key both set; the Albums tab groups the
/// same way) and distinct artists of those tracks (the Artists tab's rows).
/// Shared by the scan summary and the library overview so both count alike.
/// The albums are counted from the visible songs in table order: walking the
/// album key index instead jumps to another page for every song of an album
/// that is spread over the table.
String visibleCountsSelect([String extra = '']) {
  // [extra] narrows the tracks; it stands in each of the three counts.
  final visible = '${visibleTrackWhere('t')}$extra';
  return '(SELECT COUNT(*) FROM tracks t WHERE $visible) AS tracks, '
      '(SELECT COUNT(*) FROM (SELECT DISTINCT t.album_artist_key, '
      't.album_title_key FROM tracks t INDEXED BY tracks_visible WHERE $visible '
      'AND t.album_artist_key IS NOT NULL '
      'AND t.album_title_key IS NOT NULL)) AS albums, '
      '(SELECT COUNT(DISTINCT a.artist_key) FROM track_artists a '
      'JOIN tracks t ON t.id = a.track_id WHERE $visible) AS artists';
}

/// Counts the visible library.
Future<LibraryCounts> countsForFinished(AppDatabase db) async {
  final row = await db
      .customSelect(
        'SELECT ${visibleCountsSelect()}',
        readsFrom: {db.tracks, db.trackArtists},
      )
      .getSingle();
  return LibraryCounts(
    tracks: row.read<int>('tracks'),
    albums: row.read<int>('albums'),
    artists: row.read<int>('artists'),
  );
}
