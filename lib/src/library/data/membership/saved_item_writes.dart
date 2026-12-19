import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../../database/database.dart' hide SavedItems;
import '../../../foundation/ids/ulid.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/membership/library_membership.dart' show HeldSavedRow;
import '../../domain/membership/saved_items.dart';
import '../playlists/playlist_sql.dart';

/// JSON path inside `saved_items.snapshot_json` holding the unique action id
/// while a row is tombstoned by [unsaveWrite]. Removed on undo and overwritten
/// on re-save so live rows contain display snapshot fields only.
const _unsaveActionPath = r'$._unsave';

/// JSON key/path inside `saved_items.snapshot_json` mapping tombstoned
/// `track_id` strings to the unique removal action id written by
/// [tombstoneSavedItemHoldsWrite]. Preserved across refreshes, cleaned on
/// undo/commit, and overwritten on full re-save.
const _holdRemovesKey = '_holdRemoves';
const _holdRemovesPath = r'$._holdRemoves';

/// Validates that [kind] is a saveable collection kind (`album` or
/// `playlist_remote`). Throws [ArgumentError] otherwise.
void requireSavedItemKind(String kind) {
  if (kind != SavedItemKind.album && kind != SavedItemKind.playlistRemote) {
    throw ArgumentError.value(kind, 'kind', 'must be album or playlist_remote');
  }
}

/// SQL `EXISTS` predicate true when [trackColumn] has a non-tombstoned row in
/// a live saved item (excluding `saved_item_id = ?` when [excludeItemParam] is
/// true).
String savedItemHolderSql(
  String trackColumn, {
  bool excludeItemParam = false,
}) =>
    'EXISTS ('
    'SELECT 1 FROM saved_item_tracks hold_sit '
    'JOIN saved_items hold_si ON hold_si.id = hold_sit.saved_item_id '
    'WHERE hold_sit.track_id = $trackColumn '
    'AND hold_sit.deleted_at IS NULL '
    'AND hold_si.deleted_at IS NULL'
    '${excludeItemParam ? ' AND hold_sit.saved_item_id <> ?' : ''}'
    ')';

/// SQL predicate true when [trackColumn] is held in the Library by a live
/// writable playlist (Favorites included) or a non-tombstoned row of a live
/// saved item (excluding `saved_item_id = ?` when [excludeItemParam] is true).
String remoteTrackHeldSql(
  String trackColumn, {
  bool excludeItemParam = false,
}) =>
    '('
    'EXISTS ('
    'SELECT 1 FROM playlist_entries hold_e '
    'JOIN (SELECT id FROM playlists WHERE $writablePlaylistPredicate) hold_p '
    'ON hold_p.id = hold_e.playlist_id '
    'WHERE hold_e.track_id = $trackColumn AND hold_e.deleted_at IS NULL'
    ') OR ${savedItemHolderSql(trackColumn, excludeItemParam: excludeItemParam)}'
    ')';

/// True when [ref] has a live `saved_items` row with at least one
/// non-tombstoned `saved_item_tracks` row.
Future<bool> isSavedQuery(AppDatabase db, SavedRef ref) async {
  requireSavedItemKind(ref.kind);
  final uid = savedItemUid(ref.sourceUid, ref.kind, ref.remoteId);
  final rows = await db
      .customSelect(
        'SELECT 1 FROM saved_items si '
        'WHERE si.uid = ? AND si.kind = ? AND si.deleted_at IS NULL '
        'AND EXISTS ('
        'SELECT 1 FROM saved_item_tracks sit '
        'WHERE sit.saved_item_id = si.id AND sit.deleted_at IS NULL'
        ') LIMIT 1',
        variables: [Variable.withString(uid), Variable.withString(ref.kind)],
      )
      .get();
  return rows.isNotEmpty;
}

/// Subset of [remoteIds] that are currently saved for [sourceUid] and [kind].
/// Looks up by deterministic `saved_items.uid` regardless of `sources` state.
Future<Set<String>> savedRemoteIdsQuery(
  AppDatabase db,
  String sourceUid,
  String kind,
  Iterable<String> remoteIds,
) async {
  requireSavedItemKind(kind);
  final byUid = <String, String>{
    for (final remoteId in remoteIds)
      savedItemUid(sourceUid, kind, remoteId): remoteId,
  };
  if (byUid.isEmpty) return const {};
  final rows = await db
      .customSelect(
        'SELECT si.uid FROM saved_items si '
        'WHERE si.uid IN $jsonEach AND si.kind = ? AND si.deleted_at IS NULL '
        'AND EXISTS ('
        'SELECT 1 FROM saved_item_tracks sit '
        'WHERE sit.saved_item_id = si.id AND sit.deleted_at IS NULL'
        ')',
        variables: [jsonList(byUid.keys), Variable.withString(kind)],
      )
      .get();
  return {for (final r in rows) byUid[r.read<String>('uid')]!};
}

/// Watches whether [ref] is currently saved (live `saved_items` row with at
/// least one non-tombstoned `saved_item_tracks` row).
Stream<bool> watchSavedQuery(AppDatabase db, SavedRef ref) {
  requireSavedItemKind(ref.kind);
  final uid = savedItemUid(ref.sourceUid, ref.kind, ref.remoteId);
  return db
      .customSelect(
        'SELECT EXISTS ('
        'SELECT 1 FROM saved_items si '
        'WHERE si.uid = ? AND si.kind = ? AND si.deleted_at IS NULL '
        'AND EXISTS ('
        'SELECT 1 FROM saved_item_tracks sit '
        'WHERE sit.saved_item_id = si.id AND sit.deleted_at IS NULL'
        ')'
        ') AS saved',
        variables: [Variable.withString(uid), Variable.withString(ref.kind)],
        readsFrom: {db.savedItems, db.savedItemTracks},
      )
      .watchSingle()
      .map((row) => row.read<int>('saved') != 0)
      .distinct();
}

/// Number of remote library songs that would leave the Library if [ref] were
/// un-saved right now.
Future<int> unsaveImpactQuery(AppDatabase db, SavedRef ref) async {
  requireSavedItemKind(ref.kind);
  final uid = savedItemUid(ref.sourceUid, ref.kind, ref.remoteId);
  final item = await db
      .customSelect(
        'SELECT id FROM saved_items '
        'WHERE uid = ? AND kind = ? AND deleted_at IS NULL',
        variables: [Variable.withString(uid), Variable.withString(ref.kind)],
      )
      .getSingleOrNull();
  if (item == null) return 0;
  final itemId = item.read<int>('id');
  final row = await db
      .customSelect(
        'SELECT COUNT(*) AS n '
        'FROM saved_item_tracks sit '
        'JOIN tracks t ON t.id = sit.track_id '
        'WHERE sit.saved_item_id = ? '
        'AND sit.deleted_at IS NULL '
        'AND sit.kept = 0 '
        "AND t.status = 'remote' "
        'AND t.in_library = 1 '
        'AND NOT ${remoteTrackHeldSql('t.id', excludeItemParam: true)}',
        variables: [Variable.withInt(itemId), Variable.withInt(itemId)],
      )
      .getSingle();
  return row.read<int>('n');
}

/// Saves or refreshes a remote album or playlist and updates library
/// membership for its non-tombstoned tracks. Caller owns the transaction.
///
/// Returns `null` when [createIfMissing] is `false` and the item is not
/// currently saved (or [ids] is empty).
Future<SavedItemSave?> saveItemWrite(
  AppDatabase db, {
  required int sourceId,
  required String sourceUid,
  required String kind,
  required String remoteId,
  required SavedItemSnapshot snapshot,
  required Iterable<TrackId> ids,
  required bool complete,
  required bool capped,
  required int now,
  required bool createIfMissing,
}) async {
  requireSavedItemKind(kind);
  final seen = <int>{};
  final uniqueIds = <int>[
    for (final id in ids)
      if (seen.add(id.value)) id.value,
  ];
  if (uniqueIds.isEmpty) {
    if (createIfMissing) {
      throw ArgumentError.value(0, 'ids', 'must not be empty');
    }
    return null;
  }
  final effectiveCapped = capped || snapshot.capped;
  final effectiveComplete = effectiveCapped ? false : complete;
  final persistedSnapshot = snapshot.capped == effectiveCapped
      ? snapshot
      : SavedItemSnapshot(
          title: snapshot.title,
          artistLine: snapshot.artistLine,
          year: snapshot.year,
          trackCount: snapshot.trackCount,
          capped: effectiveCapped,
        );
  final uid = savedItemUid(sourceUid, kind, remoteId);
  final snapshotJson = jsonEncode(persistedSnapshot.toJson());

  final existing = await db
      .customSelect(
        'SELECT si.id, si.deleted_at, '
        'EXISTS ('
        'SELECT 1 FROM saved_item_tracks sit '
        'WHERE sit.saved_item_id = si.id AND sit.deleted_at IS NULL'
        ') AS has_live_rows '
        'FROM saved_items si WHERE si.uid = ?',
        variables: [Variable.withString(uid)],
      )
      .getSingleOrNull();
  final existingId = existing?.read<int>('id');
  final existingDeletedAt = existing?.readNullable<int>('deleted_at');
  final isCurrentlySaved =
      existing != null &&
      existingDeletedAt == null &&
      existing.read<int>('has_live_rows') != 0;

  if (!createIfMissing && !isCurrentlySaved) return null;

  // Compute `kept` once from state before this write so a multi-row insert
  // cannot see `in_library = 1` set by itself.
  final excludeId = existingId ?? -1;
  final keptRows = await db
      .customSelect(
        'SELECT t.id FROM tracks t '
        'WHERE t.id IN $jsonEach '
        'AND ('
        '(t.in_library = 1 AND NOT ${savedItemHolderSql('t.id', excludeItemParam: true)}) '
        'OR EXISTS ('
        'SELECT 1 FROM saved_item_tracks hold_sit '
        'JOIN saved_items hold_si ON hold_si.id = hold_sit.saved_item_id '
        'WHERE hold_sit.track_id = t.id '
        'AND hold_sit.deleted_at IS NULL '
        'AND hold_si.deleted_at IS NULL '
        'AND hold_sit.kept = 1 '
        'AND hold_sit.saved_item_id <> ?'
        ')'
        ')',
        variables: [
          jsonList(uniqueIds),
          Variable.withInt(excludeId),
          Variable.withInt(excludeId),
        ],
      )
      .get();
  final keptIds = {for (final r in keptRows) r.read<int>('id')};
  final encodedRows = jsonEncode([
    for (var i = 0; i < uniqueIds.length; i++)
      [uniqueIds[i], i, keptIds.contains(uniqueIds[i]) ? 1 : 0],
  ]);

  final int itemId;
  if (!isCurrentlySaved) {
    final item = await insertOrRevive(
      db,
      db.savedItems,
      SavedItemsCompanion.insert(
        uid: uid,
        kind: kind,
        sourceId: sourceId,
        remoteId: remoteId,
        snapshotJson: snapshotJson,
        savedAt: now,
        updatedAt: now,
      ),
      now: now,
      reviveColumns: const {'snapshot_json', 'saved_at'},
    );
    itemId = item.id;
    // A live row with zero live track rows is kept unchanged by insertOrRevive
    // for reviveColumns; update its snapshot and saved_at explicitly.
    if (existing != null && existingDeletedAt == null) {
      await writeNotifyingOnChange(
        db,
        'UPDATE saved_items SET snapshot_json = ?, saved_at = ?, '
        'updated_at = ? WHERE id = ?',
        [
          Variable.withString(snapshotJson),
          Variable.withInt(now),
          Variable.withInt(now),
          Variable.withInt(itemId),
        ],
        {db.savedItems},
        UpdateKind.update,
      );
    }
    await writeNotifyingOnChange(
      db,
      'DELETE FROM saved_item_tracks WHERE saved_item_id = ?',
      [Variable.withInt(itemId)],
      {db.savedItemTracks},
      UpdateKind.delete,
    );
    await writeNotifyingOnChange(
      db,
      'INSERT INTO saved_item_tracks '
      '(saved_item_id, track_id, position, kept, added_at) '
      'SELECT ?, '
      "CAST(json_extract(e.value, '\$[0]') AS INTEGER), "
      "CAST(json_extract(e.value, '\$[1]') AS INTEGER), "
      "CAST(json_extract(e.value, '\$[2]') AS INTEGER), "
      '? FROM json_each(?) AS e',
      [
        Variable.withInt(itemId),
        Variable.withInt(now),
        Variable.withString(encodedRows),
      ],
      {db.savedItemTracks},
      UpdateKind.insert,
    );
  } else {
    itemId = existingId!;
    await writeNotifyingOnChange(
      db,
      'UPDATE saved_items SET snapshot_json = CASE '
      'WHEN json_valid(snapshot_json) '
      "AND json_type(snapshot_json, '$_holdRemovesPath') = 'object' "
      "THEN json_set(?, '$_holdRemovesPath', "
      "json(json_extract(snapshot_json, '$_holdRemovesPath'))) "
      'ELSE ? END, '
      'updated_at = ? WHERE id = ?',
      [
        Variable.withString(snapshotJson),
        Variable.withString(snapshotJson),
        Variable.withInt(now),
        Variable.withInt(itemId),
      ],
      {db.savedItems},
      UpdateKind.update,
    );
    await writeNotifyingOnChange(
      db,
      'INSERT INTO saved_item_tracks '
      '(saved_item_id, track_id, position, kept, added_at) '
      'SELECT ?, '
      "CAST(json_extract(e.value, '\$[0]') AS INTEGER), "
      "CAST(json_extract(e.value, '\$[1]') AS INTEGER), "
      "CAST(json_extract(e.value, '\$[2]') AS INTEGER), "
      '? FROM json_each(?) AS e '
      'WHERE 1 '
      'ON CONFLICT(saved_item_id, track_id) DO UPDATE '
      'SET position = excluded.position '
      'WHERE saved_item_tracks.deleted_at IS NULL',
      [
        Variable.withInt(itemId),
        Variable.withInt(now),
        Variable.withString(encodedRows),
      ],
      {db.savedItemTracks},
      UpdateKind.update,
    );
    if (effectiveComplete) {
      final droppedRows = await db
          .customSelect(
            'SELECT track_id FROM saved_item_tracks '
            'WHERE saved_item_id = ? AND deleted_at IS NULL '
            'AND track_id NOT IN $jsonEach',
            variables: [Variable.withInt(itemId), jsonList(uniqueIds)],
          )
          .get();
      if (droppedRows.isNotEmpty) {
        final droppedIds = [
          for (final r in droppedRows) r.read<int>('track_id'),
        ];
        final droppedJson = jsonList(droppedIds);
        await writeNotifyingOnChange(
          db,
          'DELETE FROM saved_item_tracks '
          'WHERE saved_item_id = ? AND deleted_at IS NULL '
          'AND track_id IN $jsonEach',
          [Variable.withInt(itemId), droppedJson],
          {db.savedItemTracks},
          UpdateKind.delete,
        );
        // A song dropped by a complete refresh stays in the Library and gets
        // pinned on any remaining non-tombstoned rows in other items.
        await pinSavedItemTracksWrite(db, droppedIds);
      }
    }
  }

  final added = await _syncSavedItemLibraryTracks(db, itemId, now);
  final already = uniqueIds.length > added ? uniqueIds.length - added : 0;
  return (added: added, already: already, capped: effectiveCapped);
}

/// Moves every remote song with a non-tombstoned row in [itemId] into the
/// Library (`in_library = 1, added_at = now`).
Future<int> _syncSavedItemLibraryTracks(AppDatabase db, int itemId, int now) =>
    writeNotifyingOnChange(
      db,
      'UPDATE tracks SET in_library = 1, added_at = ? '
      "WHERE status = 'remote' AND in_library = 0 "
      'AND id IN ('
      'SELECT track_id FROM saved_item_tracks '
      'WHERE saved_item_id = ? AND deleted_at IS NULL'
      ')',
      [Variable.withInt(now), Variable.withInt(itemId)],
      {db.tracks},
      UpdateKind.update,
    );

/// Tombstones the saved item [ref] and moves its unheld, unkept remote songs
/// out of the Library. Returns `null` when [ref] is already un-saved.
/// Caller owns the transaction.
Future<Unsave?> unsaveWrite(AppDatabase db, SavedRef ref, int now) async {
  requireSavedItemKind(ref.kind);
  final uid = savedItemUid(ref.sourceUid, ref.kind, ref.remoteId);
  final item = await db
      .customSelect(
        'SELECT id FROM saved_items '
        'WHERE uid = ? AND kind = ? AND deleted_at IS NULL',
        variables: [Variable.withString(uid), Variable.withString(ref.kind)],
      )
      .getSingleOrNull();
  if (item == null) return null;
  final itemId = item.read<int>('id');
  final actionId = newUlid(nowMs: now >= 0 && now < (1 << 48) ? now : null);
  final updated = await writeNotifyingOnChange(
    db,
    'UPDATE saved_items SET deleted_at = ?, updated_at = ?, '
    'snapshot_json = json_set('
    "CASE WHEN json_valid(snapshot_json) AND json_type(snapshot_json) = 'object' "
    "THEN snapshot_json ELSE '{}' END, '$_unsaveActionPath', ?) "
    'WHERE id = ? AND kind = ? AND deleted_at IS NULL',
    [
      Variable.withInt(now),
      Variable.withInt(now),
      Variable.withString(actionId),
      Variable.withInt(itemId),
      Variable.withString(ref.kind),
    ],
    {db.savedItems},
    UpdateKind.update,
  );
  if (updated == 0) return null;

  final candidates = await db
      .customSelect(
        'SELECT t.id, t.added_at '
        'FROM saved_item_tracks sit '
        'JOIN tracks t ON t.id = sit.track_id '
        'WHERE sit.saved_item_id = ? '
        'AND sit.deleted_at IS NULL '
        'AND sit.kept = 0 '
        "AND t.status = 'remote' "
        'AND t.in_library = 1 '
        'AND NOT ${remoteTrackHeldSql('t.id', excludeItemParam: true)}',
        variables: [Variable.withInt(itemId), Variable.withInt(itemId)],
      )
      .get();
  final oldAddedAt = {
    for (final r in candidates)
      TrackId(r.read<int>('id')): r.read<int>('added_at'),
  };
  await releaseUnheldWrite(db, oldAddedAt.keys, now);
  return Unsave(
    itemId: itemId,
    kind: ref.kind,
    deletedAt: now,
    actionId: actionId,
    oldAddedAt: oldAddedAt,
  );
}

/// Revives [receipt] when its tombstone stamp and action id still match,
/// restoring `in_library` and `added_at` for its songs. Stale receipts are
/// no-ops. Caller owns the transaction.
Future<void> undoUnsaveWrite(AppDatabase db, Unsave receipt, int now) async {
  requireSavedItemKind(receipt.kind);
  final revived = await writeNotifyingOnChange(
    db,
    'UPDATE saved_items SET deleted_at = NULL, updated_at = ?, '
    "snapshot_json = json_remove(snapshot_json, '$_unsaveActionPath') "
    'WHERE id = ? AND kind = ? AND deleted_at = ? '
    'AND CASE WHEN json_valid(snapshot_json) '
    "THEN json_extract(snapshot_json, '$_unsaveActionPath') END = ?",
    [
      Variable.withInt(now),
      Variable.withInt(receipt.itemId),
      Variable.withString(receipt.kind),
      Variable.withInt(receipt.deletedAt),
      Variable.withString(receipt.actionId),
    ],
    {db.savedItems},
    UpdateKind.update,
  );
  if (revived == 0) return;

  if (receipt.oldAddedAt.isNotEmpty) {
    await writeNotifyingOnChange(
      db,
      '''
      UPDATE tracks SET in_library = 1, added_at = dates.value
      FROM json_each(?) AS dates
      WHERE tracks.id = CAST(dates.key AS INTEGER)
        AND tracks.status = 'remote' AND tracks.in_library = 0
        AND EXISTS (
          SELECT 1 FROM saved_item_tracks sit
          WHERE sit.saved_item_id = ?
            AND sit.track_id = tracks.id
            AND sit.deleted_at IS NULL
        )
      ''',
      [
        Variable.withString(
          jsonEncode({
            for (final e in receipt.oldAddedAt.entries)
              e.key.value.toString(): e.value,
          }),
        ),
        Variable.withInt(receipt.itemId),
      ],
      {db.tracks},
      UpdateKind.update,
    );
  }
  // Ensure every non-tombstoned row of the revived item is in the Library
  // (e.g. a shared song whose only other holder was un-saved before undo).
  await _syncSavedItemLibraryTracks(db, receipt.itemId, now);
}

/// Deletes the tombstoned saved item of [receipt] (cascading its rows) when
/// its tombstone stamp and action id still match. Caller owns the transaction.
Future<void> commitUnsaveWrite(AppDatabase db, Unsave receipt) async {
  requireSavedItemKind(receipt.kind);
  await writeNotifyingOnChange(
    db,
    'DELETE FROM saved_items WHERE id = ? AND kind = ? AND deleted_at = ? '
    'AND CASE WHEN json_valid(snapshot_json) '
    "THEN json_extract(snapshot_json, '$_unsaveActionPath') END = ?",
    [
      Variable.withInt(receipt.itemId),
      Variable.withString(receipt.kind),
      Variable.withInt(receipt.deletedAt),
      Variable.withString(receipt.actionId),
    ],
    {db.savedItems, db.savedItemTracks},
    UpdateKind.delete,
  );
}

/// Moves remote library tracks in [ids] out of the Library when no live
/// writable playlist or live saved item holds them. Caller owns the
/// transaction.
Future<int> releaseUnheldWrite(
  AppDatabase db,
  Iterable<TrackId> ids,
  int now,
) async {
  final distinct = {for (final id in ids) id.value};
  if (distinct.isEmpty) return 0;
  return writeNotifyingOnChange(
    db,
    'UPDATE tracks SET in_library = 0, updated_at = ? '
    "WHERE status = 'remote' AND in_library = 1 "
    'AND id IN $jsonEach '
    'AND NOT ${remoteTrackHeldSql('tracks.id')}',
    [Variable.withInt(now), jsonList(distinct)],
    {db.tracks},
    UpdateKind.update,
  );
}

/// Pins [trackIds] (`kept = 1`) on every non-tombstoned `saved_item_tracks`
/// row so un-saving the owning item leaves those songs in the Library.
/// Caller owns the transaction.
Future<int> pinSavedItemTracksWrite(
  AppDatabase db,
  Iterable<int> trackIds,
) async {
  final distinct = trackIds.toSet();
  if (distinct.isEmpty) return 0;
  return writeNotifyingOnChange(
    db,
    'UPDATE saved_item_tracks SET kept = 1 '
    'WHERE track_id IN $jsonEach AND deleted_at IS NULL AND kept = 0',
    [jsonList(distinct)],
    {db.savedItemTracks},
    UpdateKind.update,
  );
}

/// Tombstones every non-tombstoned `saved_item_tracks` row of [ids] (including
/// rows of tombstoned `saved_items`, so undoing an un-save cannot revive a live
/// row of a song outside the Library), records [actionId] per affected item in
/// `saved_items.snapshot_json`, and returns the affected `(itemId, trackId)`
/// pairs. Caller owns the transaction.
Future<List<HeldSavedRow>> tombstoneSavedItemHoldsWrite(
  AppDatabase db,
  Iterable<TrackId> ids,
  int now,
  String actionId,
) async {
  final distinct = {for (final id in ids) id.value};
  if (distinct.isEmpty) return const [];
  final targets = jsonList(distinct);
  final rows = await db
      .customSelect(
        'SELECT saved_item_id, track_id FROM saved_item_tracks '
        'WHERE track_id IN $jsonEach AND deleted_at IS NULL '
        'ORDER BY saved_item_id, track_id',
        variables: [targets],
      )
      .get();
  if (rows.isEmpty) return const [];
  await writeNotifyingOnChange(
    db,
    'UPDATE saved_item_tracks SET deleted_at = ? '
    'WHERE track_id IN $jsonEach AND deleted_at IS NULL',
    [Variable.withInt(now), targets],
    {db.savedItemTracks},
    UpdateKind.update,
  );
  final held = <HeldSavedRow>[];
  final tracksByItem = <int, Map<String, String>>{};
  for (final row in rows) {
    final itemId = row.read<int>('saved_item_id');
    final trackId = row.read<int>('track_id');
    held.add((itemId: itemId, trackId: TrackId(trackId)));
    (tracksByItem[itemId] ??= <String, String>{})[trackId.toString()] =
        actionId;
  }
  final patches = {
    for (final entry in tracksByItem.entries)
      entry.key.toString(): {_holdRemovesKey: entry.value},
  };
  await db.customUpdate(
    'UPDATE saved_items SET snapshot_json = json_patch('
    "CASE WHEN json_valid(snapshot_json) AND json_type(snapshot_json) = 'object' "
    "THEN snapshot_json ELSE '{}' END, j.value) "
    'FROM json_each(?) AS j '
    'WHERE saved_items.id = CAST(j.key AS INTEGER)',
    variables: [Variable.withString(jsonEncode(patches))],
  );
  return held;
}

Future<({List<HeldSavedRow> matched, Map<String, String> updatedSnapshots})>
_matchAndStripHoldRemoves(
  AppDatabase db,
  List<HeldSavedRow> heldRows,
  String actionId,
) async {
  final tracksByItem = <int, Set<int>>{};
  for (final row in heldRows) {
    (tracksByItem[row.itemId] ??= <int>{}).add(row.trackId.value);
  }
  if (tracksByItem.isEmpty) {
    return (
      matched: const <HeldSavedRow>[],
      updatedSnapshots: const <String, String>{},
    );
  }
  final itemRows = await db
      .customSelect(
        'SELECT id, snapshot_json FROM saved_items WHERE id IN $jsonEach',
        variables: [jsonList(tracksByItem.keys)],
      )
      .get();
  final matched = <HeldSavedRow>[];
  final updatedSnapshots = <String, String>{};
  for (final row in itemRows) {
    final itemId = row.read<int>('id');
    final raw = row.read<String>('snapshot_json');
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      continue;
    }
    if (decoded is! Map<String, Object?>) continue;
    final holds = decoded[_holdRemovesKey];
    if (holds is! Map<String, Object?>) continue;
    var changed = false;
    for (final trackId in tracksByItem[itemId]!) {
      final key = trackId.toString();
      if (holds[key] == actionId) {
        matched.add((itemId: itemId, trackId: TrackId(trackId)));
        holds.remove(key);
        changed = true;
      }
    }
    if (changed) {
      if (holds.isEmpty) {
        decoded.remove(_holdRemovesKey);
      }
      updatedSnapshots[itemId.toString()] = jsonEncode(decoded);
    }
  }
  return (matched: matched, updatedSnapshots: updatedSnapshots);
}

Future<void> _writeItemSnapshots(
  AppDatabase db,
  Map<String, String> updatedSnapshots,
) async {
  if (updatedSnapshots.isEmpty) return;
  await db.customUpdate(
    'UPDATE saved_items SET snapshot_json = j.value '
    'FROM json_each(?) AS j '
    'WHERE saved_items.id = CAST(j.key AS INTEGER)',
    variables: [Variable.withString(jsonEncode(updatedSnapshots))],
  );
}

/// SQL statement executed by [reviveSavedItemHoldsWrite]. Exposed for query
/// plan verification so regressions to table or correlated JSON scans fail
/// tests directly.
@visibleForTesting
const reviveSavedItemHoldsSql =
    'UPDATE saved_item_tracks SET deleted_at = NULL '
    'WHERE track_id IN $jsonEach '
    'AND deleted_at = ? '
    'AND (saved_item_id, track_id) IN ('
    "SELECT CAST(json_extract(r.value, '\$[0]') AS INTEGER), "
    "CAST(json_extract(r.value, '\$[1]') AS INTEGER) "
    'FROM json_each(?) AS r'
    ')';

/// Revives [heldRows] whose per-item removal action id still equals [actionId]
/// and whose tombstone timestamp still matches [removedAt], using the
/// `saved_item_tracks_track` index without scanning the table or re-scanning
/// the JSON receipt per row. Returns the track ids that were revived.
/// Caller owns the transaction.
Future<Set<TrackId>> reviveSavedItemHoldsWrite(
  AppDatabase db,
  List<HeldSavedRow> heldRows,
  int removedAt,
  String actionId,
) async {
  if (heldRows.isEmpty) return const {};
  final (:matched, :updatedSnapshots) = await _matchAndStripHoldRemoves(
    db,
    heldRows,
    actionId,
  );
  if (matched.isEmpty) return const {};
  final trackIds = {for (final row in matched) row.trackId.value};
  final encodedPairs = jsonEncode([
    for (final row in matched) [row.itemId, row.trackId.value],
  ]);
  final revived = await writeNotifyingOnChange(
    db,
    reviveSavedItemHoldsSql,
    [
      jsonList(trackIds),
      Variable.withInt(removedAt),
      Variable.withString(encodedPairs),
    ],
    {db.savedItemTracks},
    UpdateKind.update,
  );
  if (revived == 0) return const {};
  await _writeItemSnapshots(db, updatedSnapshots);
  return {for (final row in matched) row.trackId};
}

/// Clears pending hold-removal metadata in `saved_items.snapshot_json` for
/// [heldRows] whose stored action id still matches [actionId], keeping the
/// `saved_item_tracks` tombstones intact. Caller owns the transaction.
Future<void> clearSavedItemHoldRemovesWrite(
  AppDatabase db,
  List<HeldSavedRow> heldRows,
  String actionId,
) async {
  if (heldRows.isEmpty) return;
  final (:updatedSnapshots, matched: _) = await _matchAndStripHoldRemoves(
    db,
    heldRows,
    actionId,
  );
  await _writeItemSnapshots(db, updatedSnapshots);
}

/// Deletes every tombstoned saved item made at or before [before] (epoch ms);
/// its `saved_item_tracks` rows cascade. Row tombstones of live items stay.
Future<int> purgeUnsavedItems(AppDatabase db, {required int before}) =>
    writeNotifyingOnChange(
      db,
      'DELETE FROM saved_items WHERE deleted_at IS NOT NULL '
      'AND deleted_at <= ?',
      [Variable.withInt(before)],
      {db.savedItems, db.savedItemTracks},
      UpdateKind.delete,
    );
