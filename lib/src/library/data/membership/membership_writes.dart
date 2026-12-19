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
  final heldRows = await tombstoneSavedItemHoldsWrite(db, old.keys, now);
  // Restart the GC grace period even for a song with no playlist references.
  await _updateTracks(
    db,
    'UPDATE tracks SET in_library = 0, updated_at = ? WHERE id IN $jsonEach',
    [Variable.withInt(now), targets],
  );
  return RemoteRemoval(old, removals, heldRows: heldRows, removedAt: now);
}

Future<void> undoRemoteWrite(
  AppDatabase db,
  RemoteRemoval receipt,
  int now,
) async {
  // Restore membership before reviving entries so the add trigger leaves the
  // original date alone. A newer explicit add or favorite keeps its own date.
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
          for (final e in receipt.oldAddedAt.entries)
            e.key.value.toString(): e.value,
        }),
      ),
    ],
  );
  for (final removal in receipt.playlists) {
    await undoRemovalWrite(db, removal, now);
  }
  if (receipt.heldRows.isNotEmpty && receipt.removedAt != null) {
    await reviveSavedItemHoldsWrite(db, receipt.heldRows, receipt.removedAt!);
  }
}

Future<void> commitRemoteWrite(AppDatabase db, RemoteRemoval receipt) async {
  for (final removal in receipt.playlists) {
    await commitRemovalWrite(db, removal);
  }
  if (receipt.playlists.isNotEmpty) {
    db.markTablesUpdated({db.tracks, db.playlists});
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
