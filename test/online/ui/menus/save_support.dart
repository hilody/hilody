import 'dart:async';

import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/state/actions/online_save_playlist.dart';

/// The save action of a test: records what it was asked to save and what
/// was undone; [undoFails] makes the undo throw; [undoReturns] controls the
/// boolean result of [undo].
class FakeSavePlaylist implements OnlineSavePlaylist {
  final saved = <({String title, String fallback, List<String> ids})>[];
  final undone = <PlaylistSaved>[];
  bool undoFails = false;
  bool undoReturns = true;
  bool saveFails = false;
  List<TrackId> nextAddedToLibrary = const [TrackId(1)];

  /// When set, a save waits for it before it answers.
  Completer<void>? gate;

  @override
  Future<SavePlaylistResult> save(
    String installId, {
    required String title,
    required String fallbackName,
    required List<OnlineCard> cards,
  }) async {
    saved.add((
      title: title,
      fallback: fallbackName,
      ids: [for (final c in cards) c.id],
    ));
    await gate?.future;
    if (saveFails) return const PlaylistNotSaved();
    return PlaylistSaved(
      uid: 'uid-${saved.length}',
      name: savedPlaylistName(title, fallbackName),
      count: cards.length,
      addedToLibrary: nextAddedToLibrary,
    );
  }

  final savedTracks = <({String title, List<TrackId> ids})>[];

  @override
  Future<SavePlaylistResult> saveTracks({
    required String title,
    required String fallbackName,
    required List<TrackId> ids,
  }) async {
    savedTracks.add((title: title, ids: ids));
    if (saveFails) return const PlaylistNotSaved();
    return PlaylistSaved(
      uid: 'uid-${savedTracks.length}',
      name: savedPlaylistName(title, fallbackName),
      count: ids.length,
      addedToLibrary: nextAddedToLibrary,
    );
  }

  @override
  Future<bool> undo(PlaylistSaved saved) async {
    if (undoFails) throw StateError('boom');
    undone.add(saved);
    return undoReturns;
  }
}
