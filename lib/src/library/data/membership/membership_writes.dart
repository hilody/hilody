import 'package:hilody/src/foundation/undo_break.dart';

import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../database/database.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/membership/library_membership.dart';
import '../../domain/playlists/playlist_models.dart';
import '../playlists/playlist_entry_writes.dart';
import '../playlists/playlist_sql.dart';
import 'membership_reads.dart';
import 'saved_item_writes.dart';

class _RemovalStampState {
  int? last;
}

/// Per-database monotonic removal stamp state so consecutive removals on the
/// same database receive distinct stamps even when called with equal clocks.
final _stampStateByDb = Expando<_RemovalStampState>('remoteRemovalStamp');

/// Connection-local temporary table storing the latest pending removal stamp
/// per track. Lives only in SQLite's `temp` schema, so entries publish
/// atomically on commit, roll back with outer or inner transactions, never
/// touch persisted metadata, and disappear on restart.
const _ensurePendingRemovalsSql =
    'CREATE TEMP TABLE IF NOT EXISTS pending_remote_removals ('
    'track_id INTEGER PRIMARY KEY, '
    'stamp INTEGER NOT NULL'
    ')';

int _nextRemovalStamp(AppDatabase db, int now) {
  final state = _stampStateByDb[db] ??= _RemovalStampState();
  final prev = state.last;
  final stamp = prev != null && now <= prev ? prev + 1 : now;
  state.last = stamp;
  return stamp;
}

Future<void> _ensurePendingRemovals(AppDatabase db) =>
    db.customStatement(_ensurePendingRemovalsSql);

Future<void> _recordPendingRemovals(
  AppDatabase db,
  Variable<String> targets,
  int stamp,
) async {
  await _ensurePendingRemovals(db);
  await db.customStatement(
    'INSERT INTO temp.pending_remote_removals (track_id, stamp) '
    'SELECT CAST(e.value AS INTEGER), ? FROM json_each(?) AS e '
    'WHERE 1 '
    'ON CONFLICT (track_id) DO UPDATE SET stamp = excluded.stamp',
    [stamp, targets.value],
  );
}

Future<void> _consumePendingRemovals(
  AppDatabase db,
  Variable<String> targets,
  int stamp,
) async {
  await db.customUpdate(
    'DELETE FROM temp.pending_remote_removals '
    'WHERE track_id IN $jsonEach AND stamp = ?',
    variables: [targets, Variable.withInt(stamp)],
  );
}

/// The caller owns the transaction, including any online snapshot writes.
Future<int> _updateTracks(AppDatabase db, String sql, List<Variable> args) =>
    writeNotifyingOnChange(db, sql, args, {db.tracks}, UpdateKind.update);

Future<RemoteAdd> addRemoteWrite(
  AppDatabase db,
  Iterable<TrackId> ids,
  int now,
) async {
  final distinct = ids.map((id) => id.value).toSet();
  final param = jsonList(distinct);
  const remote = "status = 'remote' AND id IN $jsonEach";
  final count =
      (await db
              .customSelect(
                'SELECT COUNT(*) AS n FROM tracks WHERE $remote',
                variables: [param],
              )
              .getSingle())
          .read<int>('n');
  final added = await _updateTracks(
    db,
    'UPDATE tracks SET in_library = 1, added_at = ? WHERE $remote AND in_library = 0',
    [Variable.withInt(now), param],
  );
  // Explicit add pins the song so un-saving a holding album/playlist keeps it.
  await pinSavedItemTracksWrite(db, distinct);
  return (
    added: added,
    already: count - added,
    notRemote: distinct.length - count,
  );
}

/// True when [current] would remove a remote library song, a Favorite, a
/// writable-playlist membership, or a saved album/playlist hold that was not
/// part of [confirmed].
bool hasUnconfirmedLoss(MembershipImpact current, MembershipImpact confirmed) {
  for (final id in current.remoteInLibrary) {
    if (!confirmed.remoteInLibrary.contains(id)) return true;
  }
  for (final id in current.favoriteRemote) {
    if (!confirmed.favoriteRemote.contains(id)) return true;
  }
  for (final entry in current.playlistsByTrack.entries) {
    final allowed = confirmed.playlistsByTrack[entry.key];
    if (allowed == null) return true;
    final allowedUids = {for (final p in allowed) p.uid};
    for (final p in entry.value) {
      if (!allowedUids.contains(p.uid)) return true;
    }
  }
  for (final entryUid in current.writableEntryUids) {
    if (!confirmed.writableEntryUids.contains(entryUid)) return true;
  }
  for (final id in current.savedHeld) {
    if (!confirmed.savedHeld.contains(id)) return true;
  }
  for (final hold in current.savedHeldRows) {
    if (!confirmed.savedHeldRows.contains(hold)) return true;
  }
  return false;
}

/// Removes online [ids] only if their current loss is within [confirmed];
/// otherwise writes nothing and returns [RemovalImpactChanged].
Future<ConfirmedRemoval<RemoteRemoval>> removeRemoteConfirmedWrite(
  AppDatabase db,
  Iterable<TrackId> ids,
  int now, {
  required MembershipImpact confirmed,
}) async {
  final selected = ids.toSet();
  final current = await impactQuery(db, selected);
  if (hasUnconfirmedLoss(current, confirmed)) {
    return RemovalImpactChanged(current);
  }
  return RemovalApplied(await removeRemoteWrite(db, selected, now));
}

Future<RemoteRemoval> removeRemoteWrite(
  AppDatabase db,
  Iterable<TrackId> ids,
  int now,
) async {
  final rows = await db
      .customSelect(
        "SELECT id, added_at FROM tracks WHERE status = 'remote' AND in_library = 1 AND id IN $jsonEach",
        variables: [jsonList(ids.map((id) => id.value))],
      )
      .get();
  final old = {
    for (final row in rows)
      TrackId(row.read<int>('id')): row.read<int>('added_at'),
  };
  if (old.isEmpty) return RemoteRemoval(old, const []);
  final stamp = _nextRemovalStamp(db, now);
  final targets = jsonList(old.keys.map((id) => id.value));
  final entries = await db
      .customSelect(
        'SELECT p.uid AS list_uid, e.uid $writableEntries ORDER BY p.uid',
        variables: [targets],
      )
      .get();
  final groups = <String, List<String>>{};
  for (final row in entries) {
    (groups[row.read<String>('list_uid')] ??= []).add(row.read<String>('uid'));
  }
  final removals = <PlaylistRemoval>[];
  for (final group in groups.entries) {
    final removal = await removeEntriesWrite(db, group.key, group.value, stamp);
    if (removal != null) removals.add(removal);
  }
  final heldRows = await tombstoneSavedItemHoldsWrite(db, old.keys, stamp);
  // Restart the GC grace period even for a song with no playlist references.
  await _updateTracks(
    db,
    'UPDATE tracks SET in_library = 0, updated_at = ? WHERE id IN $jsonEach',
    [Variable.withInt(now), targets],
  );
  await _recordPendingRemovals(db, targets, stamp);
  return RemoteRemoval(old, removals, heldRows: heldRows, removedAt: stamp);
}

Future<PlaylistRemoval?> _filterPlaylistRemoval(
  AppDatabase db,
  PlaylistRemoval removal,
  Set<TrackId> matchedIds,
) async {
  if (removal.entryUids.isEmpty || matchedIds.isEmpty) return null;
  final rows = await db
      .customSelect(
        'SELECT uid FROM playlist_entries '
        'WHERE uid IN $jsonEach AND track_id IN $jsonEach',
        variables: [
          jsonList(removal.entryUids),
          jsonList(matchedIds.map((id) => id.value)),
        ],
      )
      .get();
  if (rows.isEmpty) return null;
  return PlaylistRemoval(
    playlistUid: removal.playlistUid,
    entryUids: [for (final r in rows) r.read<String>('uid')],
    removedAt: removal.removedAt,
  );
}

Future<void> undoRemoteWrite(
  AppDatabase db,
  RemoteRemoval receipt,
  int now,
) async {
  final stamp = receipt.removedAt;
  if (receipt.oldAddedAt.isEmpty || stamp == null) return;
  await _ensurePendingRemovals(db);
  final targetList = jsonList(receipt.oldAddedAt.keys.map((id) => id.value));
  final matchedRows = await db
      .customSelect(
        'SELECT t.id, t.in_library '
        'FROM tracks t '
        'JOIN temp.pending_remote_removals p ON p.track_id = t.id '
        'WHERE t.id IN $jsonEach '
        "AND t.status = 'remote' "
        'AND p.stamp = ?',
        variables: [targetList, Variable.withInt(stamp)],
      )
      .get();
  if (matchedRows.isEmpty) {
    await _consumePendingRemovals(db, targetList, stamp);
    return;
  }

  final matchedIds = <TrackId>{};
  final restoreIds = <TrackId>[];
  final alreadyInLibrary = <int>[];
  for (final row in matchedRows) {
    final id = TrackId(row.read<int>('id'));
    matchedIds.add(id);
    if (row.read<int>('in_library') == 1) {
      alreadyInLibrary.add(id.value);
    } else {
      restoreIds.add(id);
    }
  }

  // Restore membership before reviving entries so the add trigger leaves the
  // original date alone. A newer explicit add or favorite keeps its own date.
  if (restoreIds.isNotEmpty) {
    await _updateTracks(
      db,
      '''
      UPDATE tracks SET in_library = 1, added_at = dates.value
      FROM json_each(?) AS dates
      WHERE tracks.id = CAST(dates.key AS INTEGER)
        AND tracks.status = 'remote' AND tracks.in_library = 0
    ''',
      [
        Variable.withString(
          jsonEncode({
            for (final id in restoreIds)
              id.value.toString(): receipt.oldAddedAt[id]!,
          }),
        ),
      ],
    );
  }
  final allMatched = matchedIds.length == receipt.oldAddedAt.length;
  for (final removal in receipt.playlists) {
    final filtered = allMatched
        ? removal
        : await _filterPlaylistRemoval(db, removal, matchedIds);
    if (filtered != null) {
      await undoRemovalWrite(db, filtered, now);
    }
  }
  if (receipt.heldRows.isNotEmpty) {
    final matchedHolds = allMatched
        ? receipt.heldRows
        : [
            for (final row in receipt.heldRows)
              if (matchedIds.contains(row.trackId)) row,
          ];
    if (matchedHolds.isNotEmpty) {
      final revivedTracks = await reviveSavedItemHoldsWrite(
        db,
        matchedHolds,
        stamp,
      );
      if (alreadyInLibrary.isNotEmpty && revivedTracks.isNotEmpty) {
        final toPin = [
          for (final id in alreadyInLibrary)
            if (revivedTracks.contains(TrackId(id))) id,
        ];
        if (toPin.isNotEmpty) {
          await pinSavedItemTracksWrite(db, toPin);
        }
      }
    }
  }
  await _consumePendingRemovals(db, targetList, stamp);
}

Future<void> commitRemoteWrite(AppDatabase db, RemoteRemoval receipt) async {
  final stamp = receipt.removedAt;
  if (receipt.oldAddedAt.isEmpty || stamp == null) return;
  await _ensurePendingRemovals(db);
  final targetList = jsonList(receipt.oldAddedAt.keys.map((id) => id.value));
  final matchedRows = await db
      .customSelect(
        'SELECT t.id '
        'FROM tracks t '
        'JOIN temp.pending_remote_removals p ON p.track_id = t.id '
        'WHERE t.id IN $jsonEach '
        "AND t.status = 'remote' "
        'AND p.stamp = ?',
        variables: [targetList, Variable.withInt(stamp)],
      )
      .get();
  final matchedIds = {
    for (final row in matchedRows) TrackId(row.read<int>('id')),
  };
  if (matchedIds.isNotEmpty) {
    final allMatched = matchedIds.length == receipt.oldAddedAt.length;
    var committedPlaylist = false;
    for (final removal in receipt.playlists) {
      final filtered = allMatched
          ? removal
          : await _filterPlaylistRemoval(db, removal, matchedIds);
      if (filtered != null) {
        await commitRemovalWrite(db, filtered);
        committedPlaylist = true;
      }
    }
    if (committedPlaylist) {
      db.markTablesUpdated({db.tracks, db.playlists});
    }
  }
  await _consumePendingRemovals(db, targetList, stamp);
}

Future<Exclusion> excludeWrite(
  AppDatabase db,
  Iterable<TrackId> ids,
  int now,
) async {
  final rows = await db
      .customSelect(
        "SELECT id FROM tracks WHERE status != 'remote' AND excluded_at IS NULL AND id IN $jsonEach",
        variables: [jsonList(ids.map((id) => id.value))],
      )
      .get();
  final changed = rows.map((row) => row.read<int>('id'));
  if (changed.isNotEmpty) {
    await _updateTracks(
      db,
      'UPDATE tracks SET excluded_at = ? WHERE id IN $jsonEach',
      [Variable.withInt(now), jsonList(changed)],
    );
  }
  return Exclusion(changed.map(TrackId.new), now);
}

/// The one place a song stops being excluded. Each such song is marked, see
/// [unexcludedPart].
Future<int> restoreWrite(
  AppDatabase db, {
  Iterable<TrackId>? ids,
  int? excludedAt,
}) => db.transaction(() async {
  final where =
      'excluded_at IS NOT NULL'
      '${ids == null ? '' : ' AND id IN $jsonEach'}'
      '${excludedAt == null ? '' : ' AND excluded_at = ?'}';
  final args = <Variable<Object>>[
    if (ids != null) jsonList(ids.map((id) => id.value)),
    if (excludedAt != null) Variable.withInt(excludedAt),
  ];
  if (undoBreak != 3) {
    await db.customInsert(
      'INSERT OR IGNORE INTO restore_pending (part, row_key, payload) '
      "SELECT '$unexcludedPart', uid, '{}' FROM tracks WHERE $where",
      variables: args,
      updates: {db.restorePending},
    );
  }
  return _updateTracks(
    db,
    'UPDATE tracks SET excluded_at = NULL WHERE $where',
    args,
  );
});
