import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/track_visibility.dart';
import 'package:kanaru/src/library/data/scan/library_counts.dart';

import '../../database/support/test_db.dart';

/// Freezes the plan of the library counts: the song count is answered from
/// the covering `tracks_visible` index alone, and no part of it walks the
/// status index. The SQL is the production builder.
void main() {
  test('the song count reads the covering visible-track index', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final rows = await db
        .customSelect(
          'EXPLAIN QUERY PLAN SELECT COUNT(*) FROM tracks t '
          'WHERE ${visibleTrackWhere('t')}',
        )
        .get();
    final plan = [for (final r in rows) r.read<String>('detail')];
    expect(plan, [
      'SCAN t USING COVERING INDEX tracks_visible',
    ], reason: '$plan');
  });

  test('the counts statement never walks the status index', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final rows = await db
        .customSelect('EXPLAIN QUERY PLAN SELECT ${visibleCountsSelect()}')
        .get();
    final plan = [for (final r in rows) r.read<String>('detail')];
    expect(
      plan.any((d) => d.contains('tracks_status')),
      isFalse,
      reason: '$plan',
    );
    expect(
      plan.where((d) => d.contains('USING COVERING INDEX tracks_visible')),
      isNotEmpty,
      reason: '$plan',
    );
  });
}
