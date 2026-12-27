import 'package:drift/drift.dart';

import '../../../database/app_database.dart';

/// The condition "the `alias` track is of a source of one of [kinds]" ("of no
/// such source" with [others]) and its bound variables; no condition when
/// [kinds] is null.
({String sql, List<Variable<String>> variables}) sourceKindWhere(
  String alias,
  Set<String>? kinds, {
  bool others = false,
}) => kinds == null
    ? (sql: '', variables: const [])
    : (
        sql:
            ' AND $alias.source_id ${others ? 'NOT IN' : 'IN'} '
            '(SELECT id FROM sources WHERE kind IN '
            '(${List.filled(kinds.length, '?').join(',')}))',
        variables: [for (final kind in kinds) Variable.withString(kind)],
      );

/// [kinds] while the library has a source of another kind, else null: with
/// nothing to keep out, every statement stays the one that names no kind, and
/// keeps its plan.
Future<Set<String>?> narrowingKinds(AppDatabase db, Set<String>? kinds) async {
  if (kinds == null) return null;
  final other = await db
      .customSelect(
        'SELECT 1 FROM sources WHERE kind NOT IN '
        '(${List.filled(kinds.length, '?').join(',')}) LIMIT 1',
        variables: [for (final kind in kinds) Variable.withString(kind)],
      )
      .get();
  return other.isEmpty ? null : kinds;
}
