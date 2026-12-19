import 'package:drift/drift.dart';

import 'tables.dart';

/// The membership part of the `lib` rule that does not depend on
/// `dup_hidden`: a `present` row that is not excluded, or a `remote` row the
/// user put in the Library. Bulk writers that change `status` or `dup_hidden`
/// set `lib` in the same `UPDATE` with it, so the `tracks_lib_update` trigger
/// finds the column right and skips its correcting write (each row is written
/// once, not twice). A test keeps it equal to the trigger text; the triggers
/// stay the guard for every other writer.
const libraryMembershipCore =
    "((status = 'present' AND excluded_at IS NULL) "
    "OR (status = 'remote' AND in_library = 1))";

final _aliasPattern = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');

/// SQL condition for library views: rows of `tracks` (aliased [alias]) that
/// are in the library, i.e. `lib = 1`. `lib` is kept by triggers
/// (`library_membership_triggers.drift`): a `present` row that is not
/// excluded (Loại) and not hidden by duplicate hiding, or a `remote` row the
/// user put in the Library. `missing` and `hidden` rows never show.
/// Lifecycle helpers already set `hidden` for removed sources and disabled
/// mounts, so no source join is needed.
///
/// With [useIndex] false the term is written `+lib`, so SQLite cannot pick
/// the partial `tracks_visible` index for it. Use it when another condition
/// of the query is far more selective (an album key list): the app never
/// runs `ANALYZE`, and without statistics SQLite scans every visible track
/// instead of looking the albums up. Never write `+alias.lib` by hand
/// elsewhere: it hides the partial index from every query that includes it.
///
/// Throws [ArgumentError] when [alias] is not a plain SQL identifier.
String visibleTrackWhere(String alias, {bool useIndex = true}) {
  _checkAlias(alias);
  return '${useIndex ? '' : '+'}$alias.lib = 1';
}

/// SQL condition for rows that are files on disk (`status = 'present'`); the
/// term of [localFileWhere] without `lib`. With [useIndex] false it is written
/// `+status`, so SQLite cannot choose `tracks_status` (a scope that is already
/// narrowed by a more selective key: an album, a language, a child-table key).
///
/// Throws [ArgumentError] when [alias] is not a plain SQL identifier.
String presentFileWhere(String alias, {bool useIndex = true}) {
  _checkAlias(alias);
  return "${useIndex ? '' : '+'}$alias.status = '${TrackStatus.present}'";
}

/// SQL condition for visible file rows (local or cloud): `lib = 1` and
/// `status = 'present'`. Reads that require a file use it
/// (the folder tree, a folder's songs): a remote row has no folder. For the
/// folder tree the `status` term keeps `tracks_status (status, source_id)` as
/// the access path; a folder's songs use the unique `(source_id, locator)`
/// index.
///
/// Throws [ArgumentError] when [alias] is not a plain SQL identifier.
String localFileWhere(String alias) =>
    '${visibleTrackWhere(alias)} AND ${presentFileWhere(alias)}';

/// Rows of the tiny partial index `tracks_online_library`: online songs the
/// user put in the Library. [onlineLibraryFrom] and [onlineLibraryWhere] are
/// used together as `FROM ${onlineLibraryFrom('o')} WHERE ${onlineLibraryWhere('o')}`.
/// `INDEXED BY` is needed: without statistics the planner prefers an equality
/// search on `tracks_status` and reads every remote row.
///
/// Throws [ArgumentError] when [alias] is not a plain SQL identifier.
String onlineLibraryFrom(String alias) {
  _checkAlias(alias);
  return 'tracks $alias INDEXED BY tracks_online_library';
}

/// The condition of [onlineLibraryFrom]; it matches the index's own WHERE.
String onlineLibraryWhere(String alias) {
  _checkAlias(alias);
  return "$alias.status = '${TrackStatus.remote}' AND $alias.in_library = 1";
}

/// Excludes the online songs the user put in the Library, so with `lib = 1`
/// only local files remain. A `NOT IN` over [onlineLibraryFrom] lets `lib = 1`
/// stay a covering read of `tracks_visible`; `status = 'present'` would read
/// the wide `tracks` row of every song instead.
///
/// Throws [ArgumentError] when [alias] is not a plain SQL identifier.
String notOnlineLibraryWhere(String alias) {
  _checkAlias(alias);
  return '$alias.id NOT IN (SELECT o.id FROM ${onlineLibraryFrom('o')} '
      'WHERE ${onlineLibraryWhere('o')})';
}

void _checkAlias(String alias) {
  if (!_aliasPattern.hasMatch(alias)) {
    throw ArgumentError.value(alias, 'alias', 'must be a plain SQL identifier');
  }
}

/// SQL condition for songs that can be put in a play queue: not `missing`
/// and not `hidden`; `remote` rows count. The SQL twin of `isPlayableTrack`
/// (`media/domain/track_playable.dart`), which a test keeps in step.
///
/// Throws [ArgumentError] when [alias] is not a plain SQL identifier.
String playableTrackWhere(String alias) {
  _checkAlias(alias);
  return "$alias.status NOT IN ('${TrackStatus.missing}', '${TrackStatus.hidden}')";
}

/// SQL condition for songs that can be saved to a playlist or Favorites:
/// already in the Library (`lib = 1`) or a non-duplicate-hidden online
/// (`remote`) row. Unlike [playableTrackWhere], excluded local files
/// (`status = 'present' AND excluded_at IS NOT NULL`) are never accepted.
///
/// Throws [ArgumentError] when [alias] is not a plain SQL identifier.
String savableTrackWhere(String alias) {
  _checkAlias(alias);
  return "(${visibleTrackWhere(alias)} "
      "OR ($alias.status = '${TrackStatus.remote}' AND $alias.dup_hidden = 0))";
}

/// Typed form of [visibleTrackWhere]: use in `select(tracks)..where(...)`.
Expression<bool> isVisibleTrack($TracksTable tracks) => tracks.lib.equals(1);
