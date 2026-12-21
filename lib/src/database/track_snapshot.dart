import 'package:drift/drift.dart';

import '../foundation/ids/stable_uid.dart';
import 'exclusion_sql.dart';
import 'row_uids.dart';
import 'sqlite_errors.dart';
import 'tables.dart';

/// Columns that identify a row; never rewritten by an upsert.
const trackIdentityColumns = {'id', 'uid', 'source_id', 'locator'};

/// Columns the scanner and the online resolver own; an upsert rewrites the
/// ones its companion carries.
const trackSnapshotColumns = {
  'rel_path',
  'revision',
  'mtime_ms',
  'size_bytes',
  'start_ms',
  'end_ms',
  'song_key',
  'name_key',
  'title',
  'title_sort',
  'title_search',
  'artist',
  'album',
  'album_artist',
  'genre',
  'composer',
  'language',
  'album_display_artist',
  'artist_sort',
  'album_sort',
  'artist_search',
  'album_search',
  'album_artist_search',
  'genre_search',
  'composer_search',
  'language_detected',
  'album_artist_key',
  'album_title_key',
  'album_base_artist_key',
  'album_base_title_key',
  'cover_key',
  'cover_url',
  'web_url',
  'track_no',
  'track_total',
  'disc_no',
  'disc_total',
  'year',
  'duration_ms',
  'bitrate',
  'sample_rate',
  'bit_depth',
  'channels',
  'codec',
  'compilation',
  'release_type',
  'mb_album_id',
};

/// Columns the scanner passes own: pass versions and the last error. An
/// upsert rewrites the ones its companion carries, like the snapshot ones.
const trackScanColumns = {
  'tags_version',
  'keys_version',
  'cover_scan_version',
  'lyrics_version',
  'scan_error',
  'cover_error',
};

/// Columns the user owns; survive every snapshot upsert.
const trackUserColumns = {
  'rating',
  'rating_updated_at',
  'lyrics_offset_ms',
  'lyrics_offset_updated_at',
};

/// Columns written only by `applyDuplicateHiding` (`track_duplicates.dart`),
/// never by the snapshot upsert. (`name_key`, which it reads, is a snapshot
/// column written with the row.)
const trackDuplicateColumns = {'dup_hidden'};

/// Columns derived from the source kind and the stored row, never passed by
/// callers (`added_at` is set once on insert, `updated_at` on every write).
const trackLifecycleColumns = {
  'status',
  'missing_since',
  'added_at',
  'updated_at',
};

final _writable = {
  ...trackIdentityColumns.difference({'id'}),
  ...trackSnapshotColumns,
  ...trackScanColumns,
  'added_at',
  'updated_at',
};

/// The columns [row] carries, checked for a snapshot upsert (shared by
/// [upsertTrackSnapshot] and `upsertTrackSnapshots`): only writable columns,
/// `sourceId` and `locator` present, and the derived forms written together
/// with their source (`title` + `title_search`,
/// `composer` + `composer_search`, the album trio). Throws [ArgumentError]
/// otherwise.
Map<String, Expression<Object>> snapshotColumnsOf(TracksCompanion row) {
  final cols = row.toColumns(false);
  final bad = cols.keys.where((n) => !_writable.contains(n)).toList();
  if (bad.isNotEmpty) {
    throw ArgumentError.value(
      bad.join(', '),
      'row',
      'not writable by a snapshot upsert (status is derived, user and '
          'lifecycle columns are never passed)',
    );
  }
  if (!row.sourceId.present || !row.locator.present) {
    throw ArgumentError('sourceId and locator are required');
  }
  // The stored forms are derived by the writer, never by the database.
  if (cols.containsKey('title') != cols.containsKey('title_search')) {
    throw ArgumentError(
      'title and title_search (searchForm(title)) go together in a row',
    );
  }
  if (cols.containsKey('composer') != cols.containsKey('composer_search')) {
    throw ArgumentError(
      'composer and composer_search (searchForm of the split names) go '
      'together in a row',
    );
  }
  final albumCols = [
    cols.containsKey('album'),
    cols.containsKey('album_title_key'),
    cols.containsKey('album_artist_key'),
  ];
  if (albumCols.any((c) => c != albumCols.first)) {
    throw ArgumentError(
      'album, album_title_key and album_artist_key (albumKeyFor) go '
      'together in a row',
    );
  }
  return cols;
}

enum SnapshotStatusPolicy {
  derived,
  scanInScope,
  remoteRef,
  promotePresent,
  promoteRemote;

  static SnapshotStatusPolicy promoteHidden(String target) => switch (target) {
    TrackStatus.present => promotePresent,
    TrackStatus.remote => promoteRemote,
    _ => throw ArgumentError.value(target, 'target'),
  };
  String? get insertSql => switch (this) {
    derived => null,
    scanInScope || promotePresent => "'present'",
    remoteRef || promoteRemote => "'remote'",
  };
  List<String>? get conflictSql => switch (this) {
    derived => null,
    remoteRef => const [],
    scanInScope => const ["status = 'present'", 'missing_since = NULL'],
    promotePresent || promoteRemote => const [
      "status = CASE WHEN tracks.status IN ('hidden','missing') THEN excluded.status ELSE tracks.status END",
      'missing_since = NULL',
    ],
  };
}

/// Resolve fresh identities in the writer transaction. Remote identities can
/// reclaim orphan edits, but a local path can now belong to a different file.
Future<Map<String, String>> allocateTrackUids(
  DatabaseConnectionUser db,
  String sourceUid,
  Iterable<String> locators, {
  required bool local,
}) async {
  final result = <String, String>{};
  var pending = locators.toSet().toList();
  for (var salt = 0; pending.isNotEmpty; salt++) {
    final retry = <String>[];
    for (var start = 0; start < pending.length; start += 450) {
      final candidates = {
        for (final path in pending.skip(start).take(450))
          path: salt == 0
              ? trackUid(sourceUid, path)
              : stableUid('trk', [sourceUid, path, '$salt']),
      };
      final marks = List.filled(candidates.length, '?').join(',');
      final args = candidates.values.map(Variable.withString).toList();
      final edits = local
          ? ' UNION ALL SELECT track_uid FROM track_edits WHERE track_uid IN ($marks)'
          : '';
      final used =
          (await db
                  .customSelect(
                    'SELECT uid FROM tracks WHERE uid IN ($marks)$edits',
                    variables: [...args, if (local) ...args],
                  )
                  .map((r) => r.read<String>('uid'))
                  .get())
              .toSet();
      for (final e in candidates.entries) {
        if (used.contains(e.value)) {
          retry.add(e.key);
        } else {
          result[e.key] = e.value;
        }
      }
    }
    pending = retry;
  }
  return result;
}

/// A relocated track keeps the uid derived from its original path. Retry
/// only collisions on derived identities, leaving explicit uid errors intact.
Future<T> writeWithTrackUidFallback<T>(
  DatabaseConnectionUser db,
  List<Map<String, Expression<Object>>> rows,
  Future<T> Function() write,
) async {
  try {
    return await write();
  } on Object catch (error) {
    if (!isSqliteUniqueConstraintError(error)) rethrow;
    final source = await db
        .customSelect(
          'SELECT uid,kind FROM sources WHERE id=?',
          variables: [rows.first['source_id']! as Variable],
        )
        .getSingle();
    final sourceUid = source.read<String>('uid');
    final derived = <String, Map<String, Expression<Object>>>{};
    for (final row in rows) {
      final path = (row['locator']! as Variable).value as String;
      if ((row['uid'] as Variable?)?.value == trackUid(sourceUid, path)) {
        derived[path] = row;
      }
    }
    final fresh = await allocateTrackUids(
      db,
      sourceUid,
      derived.keys,
      local: source.read<String>('kind') == SourceKind.local,
    );
    var changed = false;
    for (final e in fresh.entries) {
      if (e.value == trackUid(sourceUid, e.key)) continue;
      derived[e.key]!['uid'] = Variable(e.value);
      changed = true;
    }
    if (!changed) rethrow;
    return write();
  }
}

/// Inserts or refreshes the snapshot of one track and
/// returns `tracks.id`. [tracks] is the table instance of [db] (any database
/// on the shared connection, also inside its transaction).
///
/// [row] may also carry [trackScanColumns]. `title` and `title_search`
/// (`searchForm(title)`),
/// `composer` and `composer_search` (`searchForm(composer)`) go together in
/// the same row, and so do `album`, `album_title_key` and
/// `album_artist_key` (`albumKeyFor`; both keys null for an empty album),
/// else [ArgumentError].
///
/// [row] needs `sourceId`, `locator`, `uid`, `title`, `relPath`, `addedAt`
/// and `updatedAt`. Any other column (`id`, user columns, `status`,
/// `missing_since`) throws [ArgumentError]; by default the status comes from the
/// source kind (`plugin` gives `remote`; otherwise a new row is `present`
/// (`hidden` inside a live folder exclusion of its source) and a conflict keeps `hidden` and turns everything else `present`).
/// `missing_since` clears unless the row stays `hidden`. On conflict on
/// `(source_id, locator)` only the snapshot fields present in [row] are
/// rewritten (absent keeps the stored value, an explicit null writes null),
/// plus `updated_at`. Identity, user columns and `added_at` are untouched.
Future<int> upsertTrackSnapshot(
  DatabaseConnectionUser db,
  $TracksTable tracks,
  TracksCompanion row, {
  SnapshotStatusPolicy statusPolicy = SnapshotStatusPolicy.derived,
}) async {
  final cols = snapshotColumnsOf(row);
  final names = cols.keys.toList();
  final sourceId = cols['source_id']!;

  // Reads the source kind inside the statement; one `?` per use.
  const isPlugin =
      "(SELECT kind FROM sources WHERE id = ?) = '${SourceKind.plugin}'";
  const stays = "tracks.status = '${TrackStatus.hidden}'";
  final updates = [
    for (final n in names)
      if (trackSnapshotColumns.contains(n) || trackScanColumns.contains(n))
        '$n = excluded.$n',
    'updated_at = excluded.updated_at',
    if (statusPolicy.conflictSql case final assignments?)
      ...assignments
    else ...[
      "status = CASE WHEN $isPlugin THEN '${TrackStatus.remote}' "
          "WHEN $stays THEN '${TrackStatus.hidden}' "
          "ELSE '${TrackStatus.present}' END",
      'missing_since = CASE WHEN NOT ($isPlugin) AND $stays '
          'THEN tracks.missing_since ELSE NULL END',
    ],
  ];
  final insertStatus =
      statusPolicy.insertSql ??
      "CASE WHEN $isPlugin THEN '${TrackStatus.remote}' WHEN ${liveExclusionCovers('?', '?')} THEN '${TrackStatus.hidden}' ELSE '${TrackStatus.present}' END";
  final sql =
      'INSERT INTO tracks (${names.join(', ')}, status) '
      "VALUES (${List.filled(names.length, '?').join(', ')}, "
      "$insertStatus) "
      'ON CONFLICT (source_id, locator) DO UPDATE SET ${updates.join(', ')} '
      'RETURNING id';
  // Placeholders appear in this order: values, insert status (plugin check),
  // exclusion check (source id, locator, locator), conflict status,
  // conflict missing_since.
  final rows = await writeWithTrackUidFallback(
    db,
    [cols],
    () => db.customWriteReturning(
      sql,
      variables: [
        for (final n in names) cols[n]! as Variable,
        if (statusPolicy == SnapshotStatusPolicy.derived) ...[
          sourceId as Variable,
          sourceId,
          cols['locator']! as Variable,
          cols['locator']! as Variable,
          sourceId,
          sourceId,
        ],
      ],
      updates: {tracks},
    ),
  );
  // The indexed columns may have changed through the insert trigger.
  db.notifyUpdates({const TableUpdate('track_search')});
  return rows.single.read<int>('id');
}
