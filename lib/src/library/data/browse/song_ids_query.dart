import 'package:drift/drift.dart';

import '../../../database/database.dart';
import '../../../media/domain/library_keys.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/browse/list_sort.dart';
import '../../domain/browse/song_scope.dart';
import '../../domain/browse/sort_order.dart';
import 'scope_sql.dart';
import 'section_rank_sql.dart';

/// Ids of the visible tracks of [scope], ordered by [sort], narrowed by the
/// text [filter] (every whitespace-separated token, accents ignored, must
/// occur in the title, artist or album; an empty filter keeps everything).
///
/// Ties end with `title_sort, id` (`id` only when title is itself a key), so
/// the order is total. A nullable sort key
/// puts its NULL rows last in both directions. All user text is bound, never
/// part of the SQL string.
Future<List<TrackId>> songIds(
  AppDatabase db,
  SongScope scope,
  SortOrder sort,
  String filter,
) async {
  final q = songIdsQuery(scope, sort, filter);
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
  return [for (final r in rows) TrackId(r.read<int>('id'))];
}

/// The exact statement [songIds] runs, with its bound variables. Public so a
/// plan test checks the real SQL (ORDER BY included) for every sort.
({String sql, List<Variable> vars}) songIdsQuery(
  SongScope scope,
  SortOrder sort,
  String filter,
) {
  final where = songListWhere(scope, filter);
  return (
    sql:
        'SELECT t.id FROM ${songListFrom(sort)} '
        'WHERE ${where.sql} ORDER BY ${songOrderBy(sort)}',
    vars: where.vars,
  );
}

/// The `FROM` of a song list on `tracks t`: it joins the play counts only
/// when [sort] reads them. Shared with the type-ahead query.
String songListFrom(SortOrder sort) =>
    'tracks t'
    '${sort.contains(SortCriterion.playCount) ? ' LEFT JOIN play_stats ps ON ps.track_id = t.id' : ''}';

/// The exact statement [songCount] runs; public for the plan test.
({String sql, List<Variable> vars}) songCountQuery(SongScope scope) {
  final where = scopedVisibleWhere(scope);
  return (
    sql: 'SELECT COUNT(*) AS n FROM tracks t WHERE ${where.sql}',
    vars: where.vars,
  );
}

/// Number of visible tracks of [scope] (no filter).
Future<int> songCount(AppDatabase db, SongScope scope) async {
  final q = songCountQuery(scope);
  final row = await db
      .customSelect(
        q.sql,
        variables: q.vars,
        readsFrom: {db.tracks, ...scopeTables(db, scope)},
      )
      .getSingle();
  return row.read<int>('n');
}

/// The `WHERE` of a song list on `tracks t`: visible tracks of [scope]
/// narrowed by [filter]. Shared by the id query and the section query, so
/// both always read the same rows.
SqlWhere songListWhere(SongScope scope, String filter) {
  final where = scopedVisibleWhere(scope);
  addSongTextFilter(where, filter);
  return where;
}

final _blank = RegExp(r'\s+');

/// Narrows `tracks t` to the rows whose title, artist or album hold every word
/// of [filter].
void addSongTextFilter(SqlWhere w, String filter) {
  final tokens = searchForm(filter).split(_blank).where((t) => t.isNotEmpty);
  for (final token in tokens) {
    // char(31) keeps a token from matching across two fields.
    w.add(
      "instr(t.title_search || char(31) || coalesce(t.artist_search, '') "
      "|| char(31) || coalesce(t.album_search, ''), ?) > 0",
      [Variable.withString(token)],
    );
  }
}

/// `col` with NULLs last in either direction.
String _nullsLast(String col, bool desc) =>
    '($col IS NULL), $col${desc ? ' DESC' : ''}';

/// Name column: NULLs last, then the `#` group rank, then the text. Z to A
/// reverses rank and text, so `#` ends up last.
String _nameNullsLast(String col, bool desc) {
  final dir = desc ? ' DESC' : '';
  return '($col IS NULL), ${sectionRankSql(col)}$dir, $col$dir';
}

/// The full `ORDER BY` of a song list (ties end with `title_sort, id`), so
/// every query that must agree with the row order reuses it.
String songOrderBy(SortOrder sort) {
  final terms = [
    for (final spec in sort.specs) _term(spec.criterion, spec.descending),
  ];
  final titled = sort.contains(SortCriterion.title);
  return [...terms, if (!titled) 't.title_sort', 't.id'].join(', ');
}

String _term(SortCriterion criterion, bool d) => songOrderTerm(criterion, d);

/// The `ORDER BY` term of one song criterion. With [grouped] every column is
/// wrapped in `MIN(..)` for a `GROUP BY` of the criterion's bucket (a bucket
/// is monotone in its column, so the groups come out in row order) and a
/// track number orders by its disc alone. The one place that knows the
/// order of a criterion: rows and groups never drift apart.
String songOrderTerm(SortCriterion criterion, bool d, {bool grouped = false}) {
  String c(String col) => grouped ? 'MIN($col)' : col;
  final dir = d ? ' DESC' : '';
  return switch (criterion) {
    SortCriterion.title =>
      '${sectionRankSql(c('t.title_sort'))}$dir, ${c('t.title_sort')}$dir',
    SortCriterion.artist => _nameNullsLast(c('t.artist_search'), d),
    SortCriterion.album => _nameNullsLast(c('t.album_search'), d),
    SortCriterion.year => _nullsLast(c('t.year'), d),
    // `+` keeps SQLite from walking `tracks_added_at` and reading every wide
    // row in date order: the visible rows are read once and sorted, as for
    // the other criteria. Grouped (sections) keeps MIN(..).
    SortCriterion.dateAdded =>
      '${grouped ? c('t.added_at') : '+t.added_at'}$dir',
    SortCriterion.playCount => '${c('coalesce(ps.play_count, 0)')}$dir',
    SortCriterion.duration => _nullsLast(c('t.duration_ms'), d),
    SortCriterion.trackNumber =>
      grouped
          ? _nullsLast(c('t.disc_no'), d)
          : '${_nullsLast('t.disc_no', d)}, ${_nullsLast('t.track_no', d)}',
    SortCriterion.trackCount ||
    SortCriterion.albumCount ||
    SortCriterion.name ||
    SortCriterion.dateModified ||
    SortCriterion.playlistOrder => throw ArgumentError.value(
      criterion,
      'sort',
      'not a song criterion',
    ),
  };
}
