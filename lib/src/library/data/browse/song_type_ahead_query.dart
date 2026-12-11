import 'package:drift/drift.dart';

import '../../../database/database.dart';
import '../../../media/domain/library_keys.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/browse/list_sort.dart';
import '../../domain/browse/song_scope.dart';
import '../../domain/browse/sort_order.dart';
import 'scope_sql.dart';
import 'song_ids_query.dart';

/// First track, in the order of the list ([scope], [sort], [filter]), whose
/// sort column starts with [prefix] (accents, case and the like folded the way
/// the column is). Null when [prefix] folds to nothing or nothing matches.
///
/// The column follows the first sort criterion: title, artist or album text;
/// a number or date criterion has no text to type against, so it uses the
/// title. Runs the list's own `WHERE` and `ORDER BY`, so the answer is the row
/// the user would reach scrolling down; `LIMIT 1` keeps it cheap on 100k
/// tracks. The typed text is always bound.
Future<TrackId?> songTypeAhead(
  AppDatabase db,
  SongScope scope,
  SortOrder sort,
  String filter,
  String prefix,
) async {
  final q = songTypeAheadQuery(scope, sort, filter, prefix);
  if (q == null) return null;
  final rows = await db
      .customSelect(
        q.sql,
        variables: q.vars,
        readsFrom: {
          db.tracks,
          ...scopeTables(db, scope),
          if (sort.contains(SortCriterion.playCount)) db.playStats,
        },
      )
      .get();
  return rows.isEmpty ? null : TrackId(rows.first.read<int>('id'));
}

/// The exact statement [songTypeAhead] runs; null when [prefix] folds to the
/// empty string. Public for the plan test.
({String sql, List<Variable> vars})? songTypeAheadQuery(
  SongScope scope,
  SortOrder sort,
  String filter,
  String prefix,
) {
  final folded = sortForm(prefix);
  if (folded.isEmpty) return null;
  final where = songListWhere(scope, filter)
    ..add('substr(${typeAheadColumn(sort.primary.criterion)}, 1, ?) = ?', [
      Variable.withInt(folded.runes.length),
      Variable.withString(folded),
    ]);
  return (
    sql:
        'SELECT t.id FROM ${songListFrom(sort)} '
        'WHERE ${where.sql} ORDER BY ${songOrderBy(sort)} LIMIT 1',
    vars: where.vars,
  );
}

/// The text column a typed prefix is compared with for [criterion].
String typeAheadColumn(SortCriterion criterion) => switch (criterion) {
  SortCriterion.artist => 't.artist_search',
  SortCriterion.album => 't.album_search',
  _ => 't.title_sort',
};
