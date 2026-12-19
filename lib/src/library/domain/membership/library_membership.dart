import 'package:collection/collection.dart';

import '../../../media/domain/track_id.dart';
import '../browse/song_scope.dart';
import '../playlists/playlist_models.dart';

/// Counts distinct requested ids. Missing ids count as [notRemote].
typedef RemoteAdd = ({int added, int already, int notRemote});
typedef SongKinds = ({int local, int remote});
typedef AffectedPlaylist = ({String uid, String name});
typedef HeldSavedRow = ({int itemId, TrackId trackId});
typedef ExcludedSong = ({
  TrackId id,
  String title,
  String? artist,
  String? album,
  int excludedAt,
});

class MembershipImpact {
  const MembershipImpact({
    required this.localIds,
    required this.remoteIds,
    required this.remoteInLibrary,
    required this.favoriteRemote,
    required this.playlistsByTrack,
    this.writableEntryUids = const {},
    this.savedHeld = const {},
    this.savedHeldRows = const {},
  });

  final Set<TrackId> localIds;
  final Set<TrackId> remoteIds;
  final Set<TrackId> remoteInLibrary;
  final Set<TrackId> favoriteRemote;
  final Map<TrackId, List<AffectedPlaylist>> playlistsByTrack;

  /// Live entry uids across every writable playlist (Favorites included) for
  /// [remoteInLibrary], so a second copy added to an already-listed playlist
  /// before confirmation is detected as unconfirmed loss.
  final Set<String> writableEntryUids;

  /// Subset of [remoteInLibrary] with a non-tombstoned row in a live saved
  /// album or playlist.
  final Set<TrackId> savedHeld;

  /// Live `(itemId, trackId)` holds across every live saved album or playlist
  /// for [remoteInLibrary], so a second saved item holding an already-held
  /// song before confirmation is detected as unconfirmed loss.
  final Set<HeldSavedRow> savedHeldRows;

  int get tracksInPlaylists => playlistsByTrack.length;
}

class RemoteRemoval {
  RemoteRemoval(
    Map<TrackId, int> oldAddedAt,
    Iterable<PlaylistRemoval> playlists, {
    Iterable<HeldSavedRow> heldRows = const [],
    this.removedAt,
  }) : oldAddedAt = Map.unmodifiable(oldAddedAt),
       playlists = List.unmodifiable(playlists),
       heldRows = List.unmodifiable(heldRows);

  final Map<TrackId, int> oldAddedAt;
  final List<PlaylistRemoval> playlists;
  final List<HeldSavedRow> heldRows;

  /// Monotonic per-database removal stamp written to playlist and saved-hold
  /// tombstones and tracked in the pending removal guard.
  final int? removedAt;

  static const _dates = MapEquality<TrackId, int>();
  static const _playlists = ListEquality<PlaylistRemoval>();
  static const _holds = ListEquality<HeldSavedRow>();

  @override
  bool operator ==(Object other) =>
      other is RemoteRemoval &&
      _dates.equals(oldAddedAt, other.oldAddedAt) &&
      _playlists.equals(playlists, other.playlists) &&
      _holds.equals(heldRows, other.heldRows) &&
      removedAt == other.removedAt;

  @override
  int get hashCode => Object.hash(
    _dates.hash(oldAddedAt),
    Object.hashAll(playlists),
    Object.hashAll(heldRows),
    removedAt,
  );
}

class Exclusion {
  Exclusion(Iterable<TrackId> ids, this.excludedAt)
    : ids = Set.unmodifiable(ids);

  final Set<TrackId> ids;
  final int excludedAt;

  @override
  bool operator ==(Object other) =>
      other is Exclusion &&
      excludedAt == other.excludedAt &&
      const SetEquality<TrackId>().equals(ids, other.ids);

  @override
  int get hashCode => Object.hash(excludedAt, Object.hashAllUnordered(ids));
}

typedef MembershipRemoval = ({Exclusion local, RemoteRemoval remote});

/// Outcome of a removal checked against the [MembershipImpact] the user
/// confirmed. When the current loss is larger than confirmed, nothing is
/// written and [RemovalImpactChanged] returns the fresh impact to re-confirm.
sealed class ConfirmedRemoval<T> {
  const ConfirmedRemoval();
}

final class RemovalApplied<T> extends ConfirmedRemoval<T> {
  const RemovalApplied(this.receipt);
  final T receipt;
}

final class RemovalImpactChanged<T> extends ConfirmedRemoval<T> {
  const RemovalImpactChanged(this.impact);
  final MembershipImpact impact;
}

abstract interface class LibraryMembership {
  Future<RemoteAdd> addRemote(Iterable<TrackId> ids, int now);
  Future<RemoteRemoval> removeRemote(Iterable<TrackId> ids, int now);
  Future<ConfirmedRemoval<RemoteRemoval>> removeRemoteConfirmed(
    Iterable<TrackId> ids,
    int now, {
    required MembershipImpact confirmed,
  });
  Future<void> undoRemoteRemoval(RemoteRemoval receipt, int now);
  Future<void> commitRemoteRemoval(RemoteRemoval receipt);
  Future<Exclusion> exclude(Iterable<TrackId> ids, int now);
  Future<void> undoExclusion(Exclusion receipt);
  Future<int> restore(Iterable<TrackId> ids);
  Future<int> restoreAll();
  Future<MembershipRemoval> excludeOrRemove(Iterable<TrackId> ids, int now);
  Future<ConfirmedRemoval<MembershipRemoval>> excludeOrRemoveConfirmed(
    Iterable<TrackId> ids,
    int now, {
    required MembershipImpact confirmed,
  });
  Future<void> undoExcludeOrRemove(MembershipRemoval receipt, int now);

  Future<MembershipImpact> impactOf(Iterable<TrackId> ids);
  Future<Set<TrackId>> inLibraryOf(Iterable<TrackId> ids);
  Future<SongKinds> kindsOf(SongScope scope);
  Stream<List<ExcludedSong>> watchExcluded();
  Stream<int> watchExcludedCount();
}
