import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';

import '../../database/support/test_db.dart';

/// Freezes the plan of the Genres list: it scans `track_genres` once and
/// looks `tracks` up by rowid, with no correlated subquery.
void main() {
  test('genreSummaries scans track_genres once, tracks by rowid', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final rows = await db
        .customSelect(
          'EXPLAIN QUERY PLAN '
          'SELECT g.genre_key AS key, MIN(g.genre_name) AS name, '
          'COUNT(*) AS tracks '
          'FROM track_genres g CROSS JOIN tracks t ON t.id = g.track_id '
          "WHERE ${visibleTrackWhere('t')} "
          'GROUP BY g.genre_key ORDER BY g.genre_key',
        )
        .get();
    final plan = [for (final r in rows) r.read<String>('detail')];
    expect(plan.any((d) => d.contains('CORRELATED')), isFalse, reason: '$plan');
    final scans = plan.where((d) => d.contains('track_genres')).toList();
    expect(scans, hasLength(1), reason: '$plan');
    expect(scans.single, startsWith('SCAN'), reason: '$plan');
    expect(
      plan.any((d) => d.contains('TEMP B-TREE')),
      isFalse,
      reason: '$plan',
    );
    final tracks = plan.where((d) => d.contains(' t ')).toList();
    expect(tracks, hasLength(1), reason: '$plan');
    expect(tracks.single, contains('INTEGER PRIMARY KEY'), reason: '$plan');
  });
}
