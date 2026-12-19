import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../database/database.dart';
import '../../../foundation/ids/ulid.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/membership/library_membership.dart';
import '../../domain/playlists/playlist_models.dart';
import '../../domain/tags/extra_tags.dart' show extraTagsVersion;
import '../playlists/playlist_entry_writes.dart';
import '../playlists/playlist_sql.dart';
import 'membership_reads.dart';
import 'saved_item_writes.dart';

/// JSON key/path inside `track_details.extra_tags` holding the unique action id
/// of the latest [removeRemoteWrite] for a track, so stale receipts cannot undo
/// or commit a later removal even on equal timestamps.
const _libRemoveKey = '_libRemove';
const _libRemovePath = r'$._libRemove';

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
    final removal = await removeEntriesWrite(db, group.key, group.value, now);
    if (removal != null) removals.add(removal);
  }
  final actionId = newUlid(nowMs: now >= 0 && now < (1 << 48) ? now : null);
  final heldRows = await tombstoneSavedItemHoldsWrite(
    db,
    old.keys,
    now,
    actionId,
  );
  // Restart the GC grace period even for a song with no playlist references.
  await _updateTracks(
    db,
    'UPDATE tracks SET in_library = 0, updated_at = ? WHERE id IN $jsonEach',
    [Variable.withInt(now), targets],
  );
  await _setTrackRemoveAction(db, targets, actionId);
  return RemoteRemoval(
    old,
    removals,
    heldRows: heldRows,
    removedAt: now,
    actionId: actionId,
  );
}

Future<void> _setTrackRemoveAction(
  AppDatabase db,
  Variable<String> targets,
  String actionId,
) async {
  final freshBlob = jsonEncode({
    'v': extraTagsVersion,
    _libRemoveKey: actionId,
  });
  await db.customStatement(
    'INSERT INTO track_details (track_id, extra_tags) '
    'SELECT CAST(e.value AS INTEGER), ? FROM json_each(?) AS e '
    'WHERE 1 '
    'ON CONFLICT (track_id) DO UPDATE SET extra_tags = CASE '
    'WHEN track_details.extra_tags IS NOT NULL '
    'AND json_valid(track_details.extra_tags) '
    "AND json_type(track_details.extra_tags) = 'object' "
    "THEN json_set(track_details.extra_tags, '$_libRemovePath', ?) "
    'ELSE ? END',
    [freshBlob, targets.value, actionId, freshBlob],
  );
}

Future<void> _clearTrackRemoveAction(
  AppDatabase db,
  Iterable<TrackId> ids,
  String actionId,
) async {
  final targets = jsonList(ids.map((id) => id.value));
  const emptyVersioned = '{"v":$extraTagsVersion}';
  await db.customUpdate(
    'UPDATE track_details SET extra_tags = CASE '
    "WHEN json_remove(extra_tags, '$_libRemovePath') IN ('{}', '$emptyVersioned') "
    'THEN NULL '
    "ELSE json_remove(extra_tags, '$_libRemovePath') END "
    'WHERE track_id IN $jsonEach '
    'AND extra_tags IS NOT NULL '
    'AND json_valid(extra_tags) '
    "AND json_extract(extra_tags, '$_libRemovePath') = ?",
    variables: [targets, Variable.withString(actionId)],
  );
  await db.customUpdate(
    'DELETE FROM track_details WHERE track_id IN $jsonEach '
    'AND comment IS NULL AND extra_tags IS NULL '
    'AND lrc_locator IS NULL AND lrc_revision IS NULL AND cover_src IS NULL',
    variables: [targets],
  );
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
  final actionId = receipt.actionId;
  if (receipt.oldAddedAt.isEmpty || actionId == null) return;
  final targetList = jsonList(receipt.oldAddedAt.keys.map((id) => id.value));
  final matchedRows = await db
      .customSelect(
        'SELECT t.id, t.in_library '
        'FROM tracks t '
        'JOIN track_details td ON td.track_id = t.id '
        'WHERE t.id IN $jsonEach '
        "AND t.status = 'remote' "
        'AND td.extra_tags IS NOT NULL '
        'AND json_valid(td.extra_tags) '
        "AND json_extract(td.extra_tags, '$_libRemovePath') = ?",
        variables: [targetList, Variable.withString(actionId)],
      )
      .get();
  if (matchedRows.isEmpty) return;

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
  if (receipt.heldRows.isNotEmpty && receipt.removedAt != null) {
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
        receipt.removedAt!,
        actionId,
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
  await _clearTrackRemoveAction(db, matchedIds, actionId);
}

Future<void> commitRemoteWrite(AppDatabase db, RemoteRemoval receipt) async {
  final actionId = receipt.actionId;
  if (receipt.oldAddedAt.isEmpty || actionId == null) return;
  final targetList = jsonList(receipt.oldAddedAt.keys.map((id) => id.value));
  final matchedRows = await db
      .customSelect(
        'SELECT t.id '
        'FROM tracks t '
        'JOIN track_details td ON td.track_id = t.id '
        'WHERE t.id IN $jsonEach '
        "AND t.status = 'remote' "
        'AND td.extra_tags IS NOT NULL '
        'AND json_valid(td.extra_tags) '
        "AND json_extract(td.extra_tags, '$_libRemovePath') = ?",
        variables: [targetList, Variable.withString(actionId)],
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
    await _clearTrackRemoveAction(db, matchedIds, actionId);
  }
  if (receipt.heldRows.isNotEmpty) {
    await clearSavedItemHoldRemovesWrite(db, receipt.heldRows, actionId);
  }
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

Future<int> restoreWrite(
  AppDatabase db, {
  Iterable<TrackId>? ids,
  int? excludedAt,
}) => _updateTracks(
  db,
  'UPDATE tracks SET excluded_at = NULL WHERE excluded_at IS NOT NULL'
  '${ids == null ? '' : ' AND id IN $jsonEach'}'
  '${excludedAt == null ? '' : ' AND excluded_at = ?'}',
  [
    if (ids != null) jsonList(ids.map((id) => id.value)),
    if (excludedAt != null) Variable.withInt(excludedAt),
  ],
);
