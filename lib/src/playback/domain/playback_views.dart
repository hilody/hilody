import '../../media/domain/track_id.dart';
import 'play_intent.dart';
import 'queue_state.dart';
import 'repeat_mode.dart';

/// Where the loaded entry is. Ticks often, so it has its own provider and is
/// not part of `NowPlaying`.
class PlaybackPosition {
  const PlaybackPosition({
    required this.entryId,
    required this.position,
    this.duration,
    this.seekable = true,
  });

  static const none = PlaybackPosition(entryId: null, position: Duration.zero);

  final int? entryId;
  final Duration position;
  final Duration? duration;

  /// False while the file is not open: a seek has nothing to act on.
  final bool seekable;

  /// The length the seek bars draw: null while not [seekable], so they stay
  /// empty and locked.
  Duration? get seekDuration => seekable ? duration : null;

  @override
  bool operator ==(Object other) =>
      other is PlaybackPosition &&
      other.entryId == entryId &&
      other.position == position &&
      other.duration == duration &&
      other.seekable == seekable;

  @override
  int get hashCode => Object.hash(entryId, position, duration, seekable);
}

/// The queue as the UI lists it (play order). Equal while the list object and
/// the flags are the same.
class QueueView {
  const QueueView({
    this.items = const [],
    this.current,
    this.shuffled = false,
    this.repeat = RepeatMode.off,
    this.repeatTimes = 0,
    this.stopped = false,
  });

  final List<QueueItem> items;
  final int? current;
  final bool shuffled;
  final RepeatMode repeat;

  /// Extra plays of the current entry still to come under a counted repeat;
  /// 0 = none. The base mode stays in [repeat] and takes over when it ends.
  final int repeatTimes;

  /// Playback is stopped, or the queue ran out and waits for Play: a counted
  /// repeat cannot be armed now.
  final bool stopped;

  int get length => items.length;

  TrackId? get currentTrack => current == null ? null : items[current!].trackId;

  @override
  bool operator ==(Object other) =>
      other is QueueView &&
      identical(other.items, items) &&
      other.current == current &&
      other.shuffled == shuffled &&
      other.repeat == repeat &&
      other.repeatTimes == repeatTimes &&
      other.stopped == stopped;

  @override
  int get hashCode => Object.hash(
    identityHashCode(items),
    current,
    shuffled,
    repeat,
    repeatTimes,
    stopped,
  );
}

/// The transport state the system media controls follow: what the user asked
/// for (play, pause, stop), the volume and the speed. Playing and paused look the
/// same in `NowPlaying` for a stop, so this tells them apart.
class TransportView {
  const TransportView({
    this.intent = PlayIntent.paused,
    this.volume = 100,
    this.speed = 1,
    this.generalSpeed = 1,
    this.ownSpeed = false,
    this.silenceHeld = false,
  });

  final PlayIntent intent;

  /// 0-100.
  final int volume;

  /// Speed heard for the current entry, 0.5..2.
  final double speed;

  /// The setting used by songs without a speed of their own.
  final double generalSpeed;

  /// The current song keeps its speed, even if it equals [generalSpeed].
  final bool ownSpeed;

  /// Paused because the volume reached 0, and it plays again when the sound
  /// comes back.
  final bool silenceHeld;

  @override
  bool operator ==(Object other) =>
      other is TransportView &&
      other.silenceHeld == silenceHeld &&
      other.intent == intent &&
      other.volume == volume &&
      other.generalSpeed == generalSpeed &&
      other.ownSpeed == ownSpeed &&
      other.speed == speed;

  @override
  int get hashCode =>
      Object.hash(intent, volume, speed, generalSpeed, ownSpeed, silenceHeld);
}
