import 'package:kanaru/src/library/domain/playlists/playlist_models.dart';
import 'package:kanaru/src/library/domain/playlists/playlist_store.dart';
import 'package:kanaru/src/media/domain/track_id.dart';

/// A [PlaylistStore] that only answers `addToPlaylists`: it records the
/// tracks and the targets it was asked for and returns [answer] (or throws
/// [error]). Every other call is a test mistake.
class FavoriteStoreFake implements PlaylistStore {
  FavoriteStoreFake({int added = 0, int skipped = 0})
    : answer = AddToPlaylistsResult(
        outcomes: const [],
        goneUids: const [],
        addedTrackCount: added,
        skippedTrackCount: skipped,
      );

  AddToPlaylistsResult answer;
  Object? error;
  final tracks = <List<TrackId>>[];
  final targets = <List<String>>[];

  @override
  Future<AddToPlaylistsResult> addToPlaylists({
    required List<TrackId> tracks,
    List<String> playlistUids = const [],
    List<String> newPlaylistNames = const [],
    DuplicatePolicy policy = DuplicatePolicy.skipExisting,
  }) async {
    if (error != null) throw error!;
    this.tracks.add(tracks);
    targets.add(playlistUids);
    return answer;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}
