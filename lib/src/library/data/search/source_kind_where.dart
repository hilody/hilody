import 'package:drift/drift.dart';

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
