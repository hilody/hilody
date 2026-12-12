import 'package:kanaru/src/database/database.dart';

import 'bench_case.dart';

/// Statements that read no `tracks` column and no visibility condition: what
/// they cost depends on the machine only. `compare_bench` uses their ratio to
/// tell a slow stretch of the machine from a slow change. `control.play*` read
/// tables whose size does not depend on the local row count, so they also
/// serve a comparison of two shapes.
List<BenchCase> controlCases(AppDatabase db) {
  BenchCase control(String id, String sql) => BenchCase(
    'control.$id',
    () async => (await db.customSelect(sql).get()).length,
  );
  return [
    control('playLog', 'SELECT count(*), sum(skipped) FROM play_log'),
    control('playStats', 'SELECT count(*), sum(play_count) FROM play_stats'),
    control(
      'trackArtists',
      'SELECT artist_key, count(*) FROM track_artists GROUP BY artist_key '
          'ORDER BY artist_key',
    ),
    control(
      'trackGenres',
      'SELECT genre_key, count(*) FROM track_genres GROUP BY genre_key '
          'ORDER BY genre_key',
    ),
    control(
      'albumArtists',
      'SELECT count(DISTINCT artist_key) FROM track_album_artists',
    ),
    control(
      'ftsMatch',
      "SELECT count(*) FROM track_search WHERE track_search MATCH 'love'",
    ),
  ];
}
