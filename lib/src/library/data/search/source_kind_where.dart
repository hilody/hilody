import 'package:drift/drift.dart';

/// The condition "the `alias` track is of a source of one of [kinds]" and its
/// bound variables; no condition when [kinds] is null.
({String sql, List<Variable<String>> variables}) sourceKindWhere(
  String alias,
  Set<String>? kinds,
) => kinds == null
    ? (sql: '', variables: const [])
    : (
        sql:
            ' AND $alias.source_id IN (SELECT id FROM sources WHERE kind IN '
            '(${List.filled(kinds.length, '?').join(',')}))',
        variables: [for (final kind in kinds) Variable.withString(kind)],
      );
