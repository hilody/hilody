import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/playback_commands.dart';

/// One recorded call of [FakePlaybackCommands].
sealed class PlayCall {
  const PlayCall(this.tracks);
  final List<TrackId> tracks;
}

final class PlayTracksCall extends PlayCall {
  const PlayTracksCall(
    super.tracks, {
    required this.startIndex,
    required this.shuffle,
    required this.context,
  });
  final int? startIndex;
  final bool shuffle;
  final PlayContext context;
}

final class PlayNextCall extends PlayCall {
  const PlayNextCall(super.tracks);
}

final class EnqueueCall extends PlayCall {
  const EnqueueCall(super.tracks);
}

final class AppendCall extends PlayCall {
  const AppendCall(this.owner, super.tracks);
  final PlayContext owner;
}

/// Records calls and applies the same argument validation as the real
/// player (an empty list or a bad index throws and records nothing).
// reuse-ok: test-fake: the shared fake
class FakePlaybackCommands implements PlaybackCommands {
  final List<PlayCall> calls = [];

  /// What `playTracks` answers; false = the player refused the list.
  bool playAccepted = true;

  @override
  Future<bool> playTracks(
    List<TrackId> tracks, {
    int? startIndex,
    bool shuffle = false,
    required PlayContext context,
  }) async {
    if (tracks.isEmpty) throw ArgumentError.value(tracks, 'tracks', 'is empty');
    RangeError.checkValidIndex(startIndex ?? 0, tracks, 'startIndex');
    calls.add(
      PlayTracksCall(
        List.of(tracks),
        startIndex: startIndex,
        shuffle: shuffle,
        context: context,
      ),
    );
    return playAccepted;
  }

  @override
  Future<void> playNext(List<TrackId> tracks) async =>
      calls.add(PlayNextCall(List.of(tracks)));

  @override
  Future<void> enqueue(List<TrackId> tracks) async =>
      calls.add(EnqueueCall(List.of(tracks)));

  @override
  Future<bool> appendTo(PlayContext owner, List<TrackId> tracks) async {
    calls.add(AppendCall(owner, List.of(tracks)));
    return true;
  }
}
