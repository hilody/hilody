import 'dart:convert';

import '../foundation/undo_break.dart';

import 'package:drift/drift.dart';

import '../foundation/ids/ulid.dart';
import '../foundation/ordering/fractional_keys.dart';
import 'app_database.dart';
import 'row_uids.dart';
import 'tables.dart';
import 'track_visibility.dart';

/// `IN` operand over one JSON array parameter (see [jsonList]): no SQLite
/// variable limit, whatever the number of values.
const jsonEach = '(SELECT value FROM json_each(?))';

/// True for an entry of Favorites while a heart of an imported backup still
/// waits for its song. Removing such an entry must leave its tombstone, or the
/// retry writes the heart the user took back.
String get keptForWaitingHeart => undoBreak == 29
    ? "(playlist_id IN (SELECT id FROM playlists WHERE uid = 'favorites'))"
    : _keptForWaitingHeart;
const _keptForWaitingHeart =
    '(playlist_id IN (SELECT id FROM playlists '
    "WHERE uid = '$favoritesPlaylistUid') AND EXISTS "
    '(SELECT 1 FROM restore_pending '
    "WHERE part = 'playlist_entries' "
    "AND json_extract(payload, '\$.playlist') = '$favoritesPlaylistUid'))";

/// A JSON array of [values], bound as the single parameter of [jsonEach].
Variable<String> jsonList(Iterable<Object> values) =>
    Variable.withString(jsonEncode(values.toList()));

/// Largest `sort_key` of the playlist over **all** its rows, tombstones
/// included. Appending after it never reuses the key of a pending removal.
Future<String?> maxSortKey(AppDatabase db, int playlistId) async {
  final row = await db
      .customSelect(
        'SELECT MAX(sort_key) AS k FROM playlist_entries WHERE playlist_id = ?',
        variables: [Variable.withInt(playlistId)],
      )
      .getSingle();
  return row.readNullable<String>('k');
}

/// The probe of [notifyLibraryEntry]: `?1` playlist id, `?2` JSON id list.
/// Public for the plan test.
final libraryEntryProbeSql =
    'SELECT EXISTS (SELECT 1 FROM playlists p WHERE p.id = ? '
    "AND p.deleted_at IS NULL AND (p.kind IS NULL OR p.kind = 'favorites') "
    'AND EXISTS (SELECT 1 FROM ${onlineLibraryFrom('o')} '
    'WHERE o.id IN $jsonEach AND ${onlineLibraryWhere('o')})) AS hit';

/// Tells `tracks` readers that an online song may have entered the Library:
/// the membership triggers flip `in_library` of a `remote` row when an entry
/// of a live user playlist (or Favorites) is written, and drift cannot know
/// that from the trigger text. Notifies only when one of [trackIds] is
/// `remote` and [playlistId] is writable (`writablePlaylistPredicate`), so a
/// heart of a local song, a reorder or a saved queue wakes no `tracks`
/// reader. It runs after the entries are written, when every `remote` id of a
/// writable playlist is already in the Library, so it asks the tiny
/// `tracks_online_library` index (no wide row) whether any id is there. Call
/// it inside the writer's transaction, after the entries are written.
Future<void> notifyLibraryEntry(
  AppDatabase db,
  int playlistId,
  Iterable<int> trackIds,
) async {
  final ids = trackIds.toSet();
  if (ids.isEmpty) return;
  final row = await db
      .customSelect(
        libraryEntryProbeSql,
        variables: [Variable.withInt(playlistId), jsonList(ids)],
      )
      .getSingle();
  if (row.read<int>('hit') != 0) {
    db.notifyUpdates({const TableUpdate('tracks', kind: UpdateKind.update)});
  }
}

/// Appends one entry per id of [trackIds] (repeats kept, any track status)
/// after every existing row of the playlist, in one statement. Does not touch
/// `playlists.updated_at`. Runs inside the caller's transaction. A saved
/// queue passes `libraryEntry: false`: it never adds to the Library.
Future<void> appendEntries(
  AppDatabase db,
  int playlistId,
  List<int> trackIds,
  int now, {
  bool libraryEntry = true,
}) async {
  if (trackIds.isEmpty) return;
  final keys = generateNKeysBetween(
    await maxSortKey(db, playlistId),
    null,
    trackIds.length,
  );
  final rows = [
    for (var i = 0; i < trackIds.length; i++)
      {'u': newUlid(), 't': trackIds[i], 'k': keys[i]},
  ];
  await db.customUpdate(
    'INSERT INTO playlist_entries '
    '(uid, playlist_id, track_id, sort_key, added_at, updated_at) '
    "SELECT json_extract(value, '\$.u'), ?, json_extract(value, '\$.t'), "
    "json_extract(value, '\$.k'), ?, ? FROM json_each(?)",
    variables: [
      Variable.withInt(playlistId),
      Variable.withInt(now),
      Variable.withInt(now),
      jsonList(rows),
    ],
    updates: {db.playlistEntries},
    updateKind: UpdateKind.insert,
  );
  if (libraryEntry) await notifyLibraryEntry(db, playlistId, trackIds);
}

/// Inserts a live playlist row and returns its id. [kind], [savedAt] and the
/// `context*` columns are for saved queues (`PlaylistKind.queue`); the
/// defaults insert a normal playlist.
Future<int> insertPlaylistRow(
  AppDatabase db, {
  required String name,
  String description = '',
  required int now,
  int? originSourceId,
  String? originLocator,
  String? kind,
  int? savedAt,
  String? contextKind,
  String? contextRef,
  String? contextLabel,
}) async {
  final uid = newUlid();
  final id = await db
      .into(db.playlists)
      .insert(
        PlaylistsCompanion.insert(
          uid: uid,
          name: name,
          kind: Value(kind),
          description: Value(description),
          originSourceId: Value(originSourceId),
          originLocator: Value(originLocator),
          savedAt: Value(savedAt),
          contextKind: Value(contextKind),
          contextRef: Value(contextRef),
          contextLabel: Value(contextLabel),
          createdAt: now,
          updatedAt: now,
        ),
      );
  return id;
}

/// Uid of the live playlist row [id].
Future<String> playlistUidOf(AppDatabase db, int id) async =>
    (await db
            .customSelect(
              'SELECT uid FROM playlists WHERE id = ?',
              variables: [Variable.withInt(id)],
            )
            .getSingle())
        .read<String>('uid');
