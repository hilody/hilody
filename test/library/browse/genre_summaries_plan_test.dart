import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/data/browse/genre_language_queries.dart';

import '../../database/support/test_db.dart';

/// Freezes the plan of the Genres list: it scans `track_genres` once and
/// probes visibility in the covering `tracks_visible` index, with no
/// correlated subquery. The SQL is the production constant, so a change to
/// the query changes what is checked.
void main() {
  test(
    'genreSummaries scans track_genres once, visibility in the covering index',
    () async {
      final db = openTestDb();
      addTearDown(db.close);
      final rows = await db
          .customSelect('EXPLAIN QUERY PLAN $genreSummariesSql')
          .get();
      final plan = [for (final r in rows) r.read<String>('detail')];
      expect(
        plan.any((d) => d.contains('CORRELATED')),
        isFalse,
        reason: '$plan',
      );
      expect(plan.first, startsWith('SCAN g'), reason: '$plan');
      expect(plan.where((d) => d.startsWith('SCAN')), hasLength(1));
      expect(
        plan.any((d) => d.contains('TEMP B-TREE')),
        isFalse,
        reason: '$plan',
      );
      final tracks = plan.where((d) => d.contains(' t ')).toList();
      expect(tracks, hasLength(1), reason: '$plan');
      expect(
        tracks.single,
        contains('COVERING INDEX tracks_visible'),
        reason: '$plan',
      );
    },
  );
}
