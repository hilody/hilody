import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show listEquals;

import '../../../database/database.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/browse/list_sections.dart';
import '../../domain/browse/list_sort.dart';
import '../../domain/browse/section_keys.dart';
import '../../domain/browse/song_scope.dart';
import '../../domain/browse/sort_order.dart';
import 'scope_sql.dart';
import 'song_ids_query.dart';

/// The ordered ids of a song list and where each group starts in them.
class SongListData {
  const SongListData(this.ids, this.sections);

  final List<TrackId> ids;
  final ListSections sections;

  @override
  bool operator ==(Object other) =>
      other is SongListData &&
      other.sections == sections &&
      listEquals(other.ids, ids);

  @override
  int get hashCode => Object.hash(Object.hashAll(ids), sections);
}

/// What one group of the first criterion is keyed by: the SQL expression of
/// its bucket (monotone in the column the order uses). `added_at` is
/// milliseconds since the epoch and never negative, so the integer division
/// (which rounds toward zero) floors it.
String _bucket(SortCriterion c) => switch (c) {
  SortCriterion.title => 'substr(t.title_sort, 1, 1)',
  SortCriterion.artist => 'substr(t.artist_search, 1, 1)',
  SortCriterion.album => 'substr(t.album_search, 1, 1)',
  SortCriterion.year => 't.year',
  SortCriterion.dateAdded => 't.added_at / $addedAtBlockMs',
  SortCriterion.playCount => 'coalesce(ps.play_count, 0)',
  SortCriterion.duration => 't.duration_ms / 60000',
  SortCriterion.trackNumber => 't.disc_no',
  SortCriterion.trackCount ||
  SortCriterion.albumCount ||
  SortCriterion.name ||
  SortCriterion.dateModified ||
  SortCriterion.playlistOrder => throw ArgumentError.value(
    c,
    'sort',
    'not a song criterion',
  ),
};

/// The exact statement [songSections] runs: one row per bucket of the first
/// criterion with its row count, in list order. The `ORDER BY` is the id
/// query's own term of that criterion over `MIN(column)`, so the groups
/// follow the rows whatever that term is. Later criteria never split a
/// bucket of the first one, so they are not read.
({String sql, List<Variable> vars}) songSectionsQuery(
  SongScope scope,
  SortOrder sort,
  String filter,
) {
  final first = sort.primary;
  final where = songListWhere(scope, filter);
  final bucket = _bucket(first.criterion);
  final joinPlays = first.criterion == SortCriterion.playCount;
  return (
    sql:
        'SELECT $bucket AS b, COUNT(*) AS n FROM tracks t '
        '${joinPlays ? 'LEFT JOIN play_stats ps ON ps.track_id = t.id ' : ''}'
        'WHERE ${where.sql} GROUP BY b ORDER BY '
        '${songOrderTerm(first.criterion, first.descending, grouped: true)}',
    vars: where.vars,
  );
}

/// Groups of the list [songIds] returns for the same arguments. Read both
/// together with [songListData] so their counts agree.
Future<ListSections> songSections(
  AppDatabase db,
  SongScope scope,
  SortOrder sort,
  String filter, {
  LocalMonth localMonthOf = deviceMonth,
}) async {
  final q = songSectionsQuery(scope, sort, filter);
  final rows = await db
      .customSelect(
        q.sql,
        variables: q.vars,
        readsFrom: {
          db.tracks,
          ...scopeTables(db, scope),
          if (sort.primary.criterion == SortCriterion.playCount) db.playStats,
        },
      )
      .get();
  final criterion = sort.primary.criterion;
  return ListSections.fromBuckets([
    for (final r in rows)
      (
        key: keyOfBucket(criterion, r.data['b'], localMonthOf: localMonthOf),
        count: r.read<int>('n'),
      ),
  ]);
}

/// [songIds] and [songSections] in one transaction: one snapshot, so
/// `sections.total == ids.length` and a scan write cannot fall between the
/// two reads.
Future<SongListData> songListData(
  AppDatabase db,
  SongScope scope,
  SortOrder sort,
  String filter, {
  LocalMonth localMonthOf = deviceMonth,
}) => db.transaction(() async {
  final ids = await songIds(db, scope, sort, filter);
  final sections = await songSections(
    db,
    scope,
    sort,
    filter,
    localMonthOf: localMonthOf,
  );
  return SongListData(ids, sections);
});
