import '../../../foundation/undo_break.dart';
import '../../../database/playlist_entry_sql.dart' show jsonList;
import '../../../media/domain/library_keys.dart';
import 'import_session.dart';

/// `play_log.device_id` of an imported play.
const importedPlayDevice = 'backup';

/// Writes one batch of history. The caller wraps it in `runPlayStatsBulk`.
Future<({int plays, int unmatched, int dropped})> importPlays(
  ImportSession s,
  String batch,
) async {
  final from = lines([
    'uid',
    'track',
    'played_at',
    'listened_ms',
    'context_kind',
    'context_ref',
    'skipped',
  ]);
  final plays = await s.write(
    'INSERT INTO play_log (uid, track_id, played_at, listened_ms, device_id, '
    'context_kind, context_ref, skipped, updated_at) '
    'SELECT x.uid, t.id, x.played_at, x.listened_ms, ?, x.context_kind, '
    'CASE WHEN x.context_ref IN (SELECT value FROM json_each(?)) THEN NULL '
    'ELSE x.context_ref END, x.skipped, x.played_at '
    'FROM $from AS x JOIN restore_map AS m ON m.uid = x.track '
    // A song removed since it was matched takes no play.
    'JOIN tracks AS t ON t.id = m.track_id '
    'WHERE true ORDER BY x.n '
    'ON CONFLICT (uid) DO UPDATE SET deleted_at = NULL, updated_at = ? '
    'WHERE (play_log.deleted_at IS NOT NULL '
    'OR ${undoBreak == 204 ? 1 : 0}) AND ?',
    [
      importedPlayDevice,
      jsonList(await _foreignContexts(s, batch)).value,
      batch,
      s.now,
      s.revive ? 1 : 0,
    ],
  );
  final unmatched = await s.count(
    'SELECT count(*) AS n FROM $from AS x '
    'WHERE x.track NOT IN (SELECT uid FROM restore_map)',
    [batch],
  );
  // A lost song cleaned up since it was matched: nothing held it until now.
  final dropped = await s.count(
    'SELECT count(*) AS n FROM $from AS x '
    'JOIN restore_map AS m ON m.uid = x.track '
    'WHERE m.track_id NOT IN (SELECT id FROM tracks)',
    [batch],
  );
  return (plays: plays, unmatched: unmatched, dropped: dropped);
}

/// The context refs of [batch] that name a source of the exporting device: a
/// folder of it, or a Various Artists album scoped to one.
Future<List<String>> _foreignContexts(ImportSession s, String batch) async {
  final sources = [
    for (final row in await s.rows('SELECT uid FROM restore_source'))
      '${row.read<String>('uid')}:',
  ];
  if (undoBreak == 21) return const [];
  final refs = await s.rows(
    "SELECT DISTINCT json_extract(value, '\$.context_ref') AS r "
    'FROM json_each(?) WHERE r IS NOT NULL',
    [batch],
  );
  return [
    for (final row in refs)
      if (row.read<String>('r') case final ref
          when sources.any(ref.startsWith) ||
              (decodeKey(ref)?.contains(vaAlbumArtistPrefix) ?? false))
        ref,
  ];
}
