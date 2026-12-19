import 'package:collection/collection.dart';

import '../../../media/domain/track_id.dart';

/// Identifies one saved remote album or playlist.
typedef SavedRef = ({String sourceUid, String kind, String remoteId});

/// Result of saving or refreshing a remote album or playlist: [added] songs
/// moved `in_library` 0 -> 1 in this call, [already] is the count of the other
/// distinct tracks in the call (`uniqueIds.length - added`, which on an
/// already-saved item also includes tracks skipped because their row is
/// tombstoned), and [capped] reports whether the list was cut at the cap.
typedef SavedItemSave = ({int added, int already, bool capped});

/// Display snapshot stored on `saved_items.snapshot_json`. Holds display text
/// and counts only — no URLs or plugin internals.
class SavedItemSnapshot {
  const SavedItemSnapshot({
    required this.title,
    required this.artistLine,
    this.year,
    required this.trackCount,
    required this.capped,
  });

  factory SavedItemSnapshot.fromJson(Map<String, Object?> json) =>
      SavedItemSnapshot(
        title: json['title'] as String? ?? '',
        artistLine: json['artistLine'] as String? ?? '',
        year: json['year'] as int?,
        trackCount: json['trackCount'] as int? ?? 0,
        capped: json['capped'] as bool? ?? false,
      );

  final String title;
  final String artistLine;
  final int? year;
  final int trackCount;
  final bool capped;

  Map<String, Object?> toJson() => {
    'title': title,
    'artistLine': artistLine,
    if (year != null) 'year': year,
    'trackCount': trackCount,
    'capped': capped,
  };

  @override
  bool operator ==(Object other) =>
      other is SavedItemSnapshot &&
      title == other.title &&
      artistLine == other.artistLine &&
      year == other.year &&
      trackCount == other.trackCount &&
      capped == other.capped;

  @override
  int get hashCode => Object.hash(title, artistLine, year, trackCount, capped);
}

/// Receipt of an un-save, used to undo or commit the tombstone.
///
/// [actionId] uniquely identifies this removal action (stored with the
/// tombstone) so a stale receipt never affects a later removal even when both
/// share the same [deletedAt] timestamp. [kind] identifies the saved item kind
/// so undo and commit reject unsupported kinds before any database access.
class Unsave {
  Unsave({
    required this.itemId,
    required this.kind,
    required this.deletedAt,
    required this.actionId,
    required Map<TrackId, int> oldAddedAt,
  }) : oldAddedAt = Map.unmodifiable(oldAddedAt);

  final int itemId;
  final String kind;
  final int deletedAt;
  final String actionId;
  final Map<TrackId, int> oldAddedAt;

  static const _dates = MapEquality<TrackId, int>();

  @override
  bool operator ==(Object other) =>
      other is Unsave &&
      itemId == other.itemId &&
      kind == other.kind &&
      deletedAt == other.deletedAt &&
      actionId == other.actionId &&
      _dates.equals(oldAddedAt, other.oldAddedAt);

  @override
  int get hashCode =>
      Object.hash(itemId, kind, deletedAt, actionId, _dates.hash(oldAddedAt));
}

/// Impact of un-saving a remote album or playlist: [leaving] remote library
/// songs would leave the Library, out of [total] live songs of the item.
typedef UnsaveImpact = ({int leaving, int total});

/// Read and un-save port for saved remote albums and playlists.
abstract interface class SavedItems {
  Future<UnsaveImpact> unsaveImpact(SavedRef ref);
  Future<Unsave?> unsave(SavedRef ref, int now);
  Future<void> undoUnsave(Unsave receipt, int now);
  Future<void> commitUnsave(Unsave receipt);
  Future<Set<String>> savedRemoteIds(
    String sourceUid,
    String kind,
    Iterable<String> remoteIds,
  );
  Stream<bool> watchSaved(SavedRef ref);
}
