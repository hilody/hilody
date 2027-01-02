import '../../media/domain/play_context.dart';
import '../../media/domain/track_id.dart';

/// What the library and other modules may ask the player to do. The player
/// controller implements this and more (queue edits, seek...) behind it.
/// All calls go through one serial command queue in the implementation, in
/// call order, together with media-control commands.
abstract interface class PlaybackCommands {
  /// Replaces the queue with [tracks] (new entries, in order) and starts
  /// `tracks[startIndex]`, a song the user chose. A null [startIndex] starts
  /// at the first one without a choice (Play all). [shuffle] = queue order
  /// shuffled, the started track first, never a choice. Throws
  /// [ArgumentError] (no state change) when [tracks] is empty or [startIndex]
  /// is out of range.
  ///
  /// Returns false, changing nothing, when every song is an online one whose
  /// source cannot play it (the player says why with one notice): the running
  /// queue stays. True when the queue was replaced.
  Future<bool> playTracks(
    List<TrackId> tracks, {
    int? startIndex,
    bool shuffle = false,
    required PlayContext context,
  });

  /// Inserts new entries right after the current one, keeping their order;
  /// consecutive calls queue up behind each other (a "play next run"). With
  /// an empty queue behaves like `playTracks(tracks, context: queue)`.
  Future<void> playNext(List<TrackId> tracks);

  /// Appends new entries at the end. Same empty-queue rule.
  Future<void> enqueue(List<TrackId> tracks);

  /// Appends [tracks] at the end of the queue that was started with exactly
  /// this [owner] object (`playTracks(context: owner)`). Returns false and
  /// changes nothing when that queue is gone or empty. Never starts, resumes
  /// or moves playback, and never replaces a queue.
  Future<bool> appendTo(PlayContext owner, List<TrackId> tracks);
}

/// A play was refused because every song in the list is an online one whose
/// source is removed or locked. Thrown by the AI tool's play, which has no
/// boolean to return; carries no text of its own.
class AllTracksUnplayable implements Exception {
  const AllTracksUnplayable();

  @override
  String toString() => 'AllTracksUnplayable';
}
