import 'package:drift/drift.dart';

import '../../../database/app_database.dart';

// Whether a stored `plugin.json` says `metadata.aiAccess: false` (or nothing a
// package could have been installed with). The text starts with an optional
// byte order mark (char 65279); a removed plugin keeps it.
const _manifest = 'ltrim(manifest_json, char(65279))';
const _closedToAi =
    'SELECT install_id FROM plugins WHERE CASE WHEN json_valid($_manifest) '
    "THEN coalesce(json_type($_manifest, '\$.metadata.aiAccess'), 'true') "
    "NOT IN ('true', 'null') ELSE 0 END";

/// "a source of one of [count] kinds that the AI may read". A plugin source
/// with no row in `plugins` (restored from a backup, not installed again) has
/// no manifest to allow it.
String _readable(int count) =>
    'kind IN (${List.filled(count, '?').join(',')}) '
    "AND NOT (kind = 'plugin' AND (coalesce(root, '') IN ($_closedToAi) "
    "OR coalesce(root, '') NOT IN (SELECT install_id FROM plugins)))";

/// The condition "the `alias` track is of a source of one of [kinds] that the
/// AI may read" ("of no such source" with [others]) and its bound variables; no
/// condition when [kinds] is null. Only what the AI reads names kinds.
({String sql, List<Variable<String>> variables}) sourceKindWhere(
  String alias,
  Set<String>? kinds, {
  bool others = false,
}) => kinds == null
    ? (sql: '', variables: const [])
    : (
        sql:
            ' AND $alias.source_id ${others ? 'NOT IN' : 'IN'} '
            '(SELECT id FROM sources WHERE ${_readable(kinds.length)})',
        variables: [for (final kind in kinds) Variable.withString(kind)],
      );

/// [kinds] while the library has a source that [sourceKindWhere] keeps out,
/// else null: with nothing to keep out, every statement stays the one that
/// names no kind, and keeps its plan.
Future<Set<String>?> narrowingKinds(AppDatabase db, Set<String>? kinds) async {
  if (kinds == null) return null;
  final other = await db
      .customSelect(
        'SELECT 1 FROM sources WHERE NOT (${_readable(kinds.length)}) LIMIT 1',
        variables: [for (final kind in kinds) Variable.withString(kind)],
      )
      .get();
  return other.isEmpty ? null : kinds;
}

/// The plugin installs, removed ones included, that the AI may not see.
Future<Set<String>> pluginsClosedToAi(AppDatabase db) async => {
  for (final row in await db.customSelect(_closedToAi).get())
    row.read<String>('install_id'),
};
