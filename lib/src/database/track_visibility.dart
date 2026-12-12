import 'package:drift/drift.dart';

import 'tables.dart';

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

/// SQL condition for visible rows that are local files: `lib = 1` and
/// `status = 'present'`. Folder reads use it: a remote row has no folder, and
/// the `status` term keeps `tracks_status (status, source_id)` usable for the
/// folder lookups.
///
/// Throws [ArgumentError] when [alias] is not a plain SQL identifier.
String localFileWhere(String alias) {
  _checkAlias(alias);
  return "$alias.lib = 1 AND $alias.status = '${TrackStatus.present}'";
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
  if (!_aliasPattern.hasMatch(alias)) {
    throw ArgumentError.value(alias, 'alias', 'must be a plain SQL identifier');
  }
  return "$alias.status NOT IN ('${TrackStatus.missing}', '${TrackStatus.hidden}')";
}

/// Typed form of [visibleTrackWhere]: use in `select(tracks)..where(...)`.
Expression<bool> isVisibleTrack($TracksTable tracks) => tracks.lib.equals(1);
