import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../media/domain/play_context.dart';
import '../../../media/domain/track_id.dart';
import '../../../playback/domain/playback_commands.dart';

/// Number of the newest library play request. Every way to start playback
/// from the library (a tap, ▶, a menu's Play, the selection panel) takes a
/// number first; a scope read that finishes after a newer request started is
/// dropped, so a slow ▶ cannot replace the queue the user started afterwards.
/// One counter per [ProviderContainer].
class PlayRequests extends Notifier<int> {
  @override
  int build() => 0;

  /// Starts a library play request; the returned number is its identity.
  int begin() => ++state;

  /// Whether [request] is still the newest one.
  bool isNewest(int request) => request == state;
}

final playRequestsProvider = NotifierProvider<PlayRequests, int>(
  PlayRequests.new,
);

/// The one place that turns ids into a `playTracks` call: [shuffle] starts at
/// a random id (from [random] when given), otherwise at [startIndex]. Empty
/// [ids] play nothing. True when the queue was replaced; false for empty
/// [ids] and for a list the player refused (every song online and unable to
/// play: the running queue stays and the player says why).
Future<bool> playIds(
  PlaybackCommands commands,
  List<TrackId> ids,
  PlayContext context, {
  bool shuffle = false,
  int startIndex = 0,
  Random? random,
}) async {
  if (ids.isEmpty) return false;
  // reuse-ok: play-start: playIds, the one place that starts playback after begin()
  return commands.playTracks(
    ids,
    startIndex: shuffle ? (random ?? Random()).nextInt(ids.length) : startIndex,
    shuffle: shuffle,
    context: context,
  );
}
