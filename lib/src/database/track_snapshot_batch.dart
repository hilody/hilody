import 'package:drift/drift.dart';

import 'exclusion_sql.dart';
import 'tables.dart';
import 'track_snapshot.dart';

/// Most bound variables in one statement: the limit of every SQLite build.
const snapshotBatchMaxVariables = 999;

/// Identity columns and `added_at` keep the first occurrence of a repeated
/// locator; every other column takes the latest occurrence that has it.
const _firstWins = {'uid', 'source_id', 'locator', 'added_at'};

/// Multi-row twin of [upsertTrackSnapshot]: writes [rows], all of one source,
/// in a few statements and returns `tracks.id` per row, in the order of
/// [rows]. Column rules, status derivation and the conflict behaviour are
/// those of [upsertTrackSnapshot] (see its doc comment); the row checks are
/// the shared [snapshotColumnsOf].
///
/// Atomic: runs in its own transaction (a savepoint when the caller already
/// has one), so a failing row leaves nothing behind. Throws [ArgumentError]
/// for a bad row, rows of different sources or an unknown source, before any
/// write. An empty list returns `[]` without touching the database.
///
/// Precondition: every row is valid on its own as an insert (it carries
/// `uid`, `title`, `rel_path`, `added_at` and `updated_at`, as the writer's
/// `cardTrackRow` rows do). Merging a repeated locator may otherwise accept a
/// first occurrence that the sequential loop would refuse.
///
/// A repeated locator is merged before writing, as the sequential loop would
/// leave the row, and every position gets its id. Ids of new rows follow
/// statement order for both local and remote scans. Grouping by column set
/// can assign ids in a different order from the input rows.
Future<List<int>> upsertTrackSnapshots(
  DatabaseConnectionUser db,
  $TracksTable tracks,
  List<TracksCompanion> rows, {
  SnapshotStatusPolicy statusPolicy = SnapshotStatusPolicy.derived,
}) async {
  if (rows.isEmpty) return const [];
  final merged = <String, Map<String, Variable>>{};
  final locators = <String>[];
  Object? sourceId;
  for (final row in rows) {
    final cols = {
      for (final e in snapshotColumnsOf(row).entries)
        e.key: e.value as Variable,
    };
    final rowSource = cols['source_id']!.value;
    if (sourceId != null && sourceId != rowSource) {
      throw ArgumentError('all rows of a batch must share one source_id');
    }
    sourceId = rowSource;
    final locator = cols['locator']!.value as String;
    locators.add(locator);
    final stored = merged[locator];
    if (stored == null) {
      merged[locator] = cols;
    } else {
      for (final e in cols.entries) {
        if (!_firstWins.contains(e.key)) stored[e.key] = e.value;
      }
    }
  }
  // Rows that carry the same columns share one statement shape.
  final groups = <String, List<Map<String, Variable>>>{};
  for (final cols in merged.values) {
    final names = cols.keys.toList()..sort();
    (groups[names.join(',')] ??= []).add(cols);
  }

  final ids = await db.transaction(() async {
    final idByLocator = <String, int>{};
    final kind = await db
        .customSelect(
          'SELECT kind FROM sources WHERE id = ?',
          variables: [Variable<int>(sourceId! as int)],
        )
        .map((r) => r.read<String>('kind'))
        .getSingleOrNull();
    if (kind == null) {
      throw ArgumentError.value(sourceId, 'source_id', 'unknown source');
    }
    final plugin = kind == SourceKind.plugin;
    final probe = !plugin && statusPolicy == SnapshotStatusPolicy.derived;
    for (final group in groups.values) {
      final names = group.first.keys.toList()..sort();
      final perRow = names.length + (probe ? 3 : 0);
      final maxRows = snapshotBatchMaxVariables ~/ perRow;
      // Equal chunk sizes, so the SQL text repeats from call to call.
      final chunks = (group.length + maxRows - 1) ~/ maxRows;
      final size = (group.length + chunks - 1) ~/ chunks;
      for (var from = 0; from < group.length; from += size) {
        final chunk = group.sublist(
          from,
          from + size > group.length ? group.length : from + size,
        );
        final result = await writeWithTrackUidFallback(
          db,
          chunk,
          () => db.customWriteReturning(
            _batchSql(names, chunk.length, plugin, statusPolicy),
            variables: [
              for (final cols in chunk) ...[
                for (final n in names) cols[n]!,
                if (probe) ...[
                  cols['source_id']!,
                  cols['locator']!,
                  cols['locator']!,
                ],
              ],
            ],
            updates: {tracks},
          ),
        );
        for (final r in result) {
          idByLocator[r.read<String>('locator')] = r.read<int>('id');
        }
      }
    }
    // Inside the transaction: a missing id rolls everything back.
    return [
      for (final l in locators)
        idByLocator[l] ?? (throw StateError('no id returned for a row')),
    ];
  });
  // The indexed columns may have changed through the insert trigger.
  db.notifyUpdates({const TableUpdate('track_search')});
  return ids;
}

/// One `INSERT … VALUES (…), … ON CONFLICT … RETURNING id, locator` of
/// [count] rows with the columns [names]; the same status rules as
/// [upsertTrackSnapshot] once the source kind is known.
String _batchSql(
  List<String> names,
  int count,
  bool plugin,
  SnapshotStatusPolicy policy,
) {
  const stays = "tracks.status = '${TrackStatus.hidden}'";
  final marks = List.filled(names.length, '?').join(', ');
  final status =
      policy.insertSql ??
      (plugin
          ? "'${TrackStatus.remote}'"
          : "CASE WHEN ${liveExclusionCovers('?', '?')} "
                "THEN '${TrackStatus.hidden}' ELSE '${TrackStatus.present}' END");
  final updates = [
    for (final n in names)
      if (trackSnapshotColumns.contains(n) || trackScanColumns.contains(n))
        '$n = excluded.$n',
    'updated_at = excluded.updated_at',
    if (policy.conflictSql case final assignments?)
      ...assignments
    else if (plugin) ...[
      "status = '${TrackStatus.remote}'",
      'missing_since = NULL',
    ] else ...[
      "status = CASE WHEN $stays THEN '${TrackStatus.hidden}' "
          "ELSE '${TrackStatus.present}' END",
      'missing_since = CASE WHEN $stays THEN tracks.missing_since '
          'ELSE NULL END',
    ],
  ];
  return 'INSERT INTO tracks (${names.join(', ')}, status) VALUES '
      '${List.filled(count, '($marks, $status)').join(', ')} '
      'ON CONFLICT (source_id, locator) DO UPDATE SET ${updates.join(', ')} '
      'RETURNING id, locator';
}
