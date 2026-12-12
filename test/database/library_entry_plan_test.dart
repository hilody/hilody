import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/database/playlist_entry_sql.dart';

import 'support/test_db.dart';

/// The two statements that run for every entry written to a user playlist
/// read only small indexes, never the wide `tracks` row. Checked as the app
/// runs (no statistics) and after `ANALYZE`.
void main() {
  late AppDatabase db;

  setUp(() => db = openTestDb());
  tearDown(() => db.close());

  Future<String> explain(String sql, List<Variable> vars) async {
    final rows = await db
        .customSelect('EXPLAIN QUERY PLAN $sql', variables: vars)
        .get();
    return [for (final r in rows) r.read<String>('detail')].join('\n');
  }

  for (final stats in [false, true]) {
    final when = stats ? 'after ANALYZE' : 'without statistics';

    test(
      'the trigger probe is a covering read of tracks_visible ($when)',
      () async {
        if (stats) await db.customStatement('ANALYZE');
        final text = await explain(
          'SELECT 1 FROM tracks v INDEXED BY tracks_visible '
          'WHERE v.id = ?1 AND v.lib = 1',
          [Variable.withInt(5)],
        );
        expect(text, contains('COVERING INDEX tracks_visible'), reason: text);
      },
    );

    test('the notify probe reads tracks_online_library only ($when)', () async {
      if (stats) await db.customStatement('ANALYZE');
      final text = await explain(libraryEntryProbeSql, [
        Variable.withInt(1),
        jsonList([1, 2, 3]),
      ]);
      expect(
        text,
        contains('COVERING INDEX tracks_online_library'),
        reason: text,
      );
      expect(text, isNot(contains('tracks_status')), reason: text);
      expect(text, isNot(contains('SEARCH o USING INTEGER')), reason: text);
    });
  }
}
