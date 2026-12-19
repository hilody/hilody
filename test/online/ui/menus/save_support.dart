import 'dart:async';

import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/state/actions/online_save_playlist.dart';

/// The save action of a test: records what it was asked to save and what
/// was undone; [undoFails] makes the undo throw.
class FakeSavePlaylist implements OnlineSavePlaylist {
  final saved = <({String title, String fallback, List<String> ids})>[];
  final undone = <String>[];
  bool undoFails = false;
  bool saveFails = false;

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
    );
  }

  @override
  Future<bool> undo(PlaylistSaved saved) async {
    if (undoFails) throw StateError('boom');
    undone.add(saved.uid);
    return true;
  }
}
