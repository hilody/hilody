import 'play_failure.dart';
import 'playable.dart';
import 'repeat_mode.dart';
import 'remote_origin.dart';

/// Something the player wants the user to hear about once (a toast).
sealed class PlaybackNotice {
  const PlaybackNotice();
}

/// [count] entries were skipped in a row; [title] is the first. A null
/// [reason] means they could not play for different reasons.
class TrackSkipped extends PlaybackNotice {
  const TrackSkipped(this.title, this.reason, this.count);
  final String title;
  final UnplayableReason? reason;
  final int count;
}

/// Why an online track could not be played (track-level failures: only this
/// entry is affected and the queue moves on).
enum RemoteFailureCause {
  /// The source answered but gave no usable stream link.
  linkRefused,

  /// The stream is in a format the engine cannot play yet.
  formatUnsupported,

  /// The track no longer exists on the source.
  gone,

  /// The source has the track but does not let this user play it.
  restricted,

  /// The track is a live stream, which the app cannot play.
  live,

  /// The secure connection to the stream's host could not be made.
  insecure,

  /// Any other failure of one track.
  other,
}

/// The engine could not play [title]. Without [cause] it is a local file
/// that cannot be read. With one, [sourceName] names the source and [code] is
/// a short code such as `403` (never a host, URL or plugin message).
class TrackFailed extends PlaybackNotice {
  const TrackFailed(
    this.title, {
    this.sourceName,
    this.cause,
    this.code,
    this.count = 1,
  });
  final String title;
  final String? sourceName;
  final RemoteFailureCause? cause;
  final String? code;
  final int count;
}

/// Playback paused at the same entry because a source or the network failed,
/// nothing skipped (source- and network-level failures). One notice stands for
/// the whole queue. The emitter supplies the callbacks that act on it.
sealed class PlaybackPaused extends PlaybackNotice {
  const PlaybackPaused();
}

/// The network is down: online tracks cannot play. [retry] tries again.
class PausedOffline extends PlaybackPaused {
  const PausedOffline({required this.retry, this.next});
  final void Function() retry;

  /// Plays on with the next song; null when there is none.
  final void Function()? next;
}

/// The source answered 429 (a run paused). It can resume after [remaining];
/// [pauseLength] is the whole pause. [retry] resumes playback.
class PausedRateLimited extends PlaybackPaused {
  const PausedRateLimited({
    required this.sourceName,
    required this.pauseLength,
    required this.remaining,
    required this.retry,
  });
  final String sourceName;
  final Duration pauseLength;
  final Duration remaining;
  final void Function() retry;
}

/// The source's plugin needs a setting before it can play; the notice opens
/// the settings page of the affected source.
class PausedNeedsConfig extends PlaybackPaused {
  const PausedNeedsConfig({
    required this.sourceName,
    String? installId,
    RemoteOrigin? origin,
  }) : assert((origin == null) != (installId == null)),
       _origin = origin,
       _installId = installId;
  final String sourceName;
  // Keep const construction for callers that already have a plugin id.
  final String? _installId;
  final RemoteOrigin? _origin;
  RemoteOrigin get origin => _origin ?? PluginOrigin(_installId!);
  String get installId => (origin as PluginOrigin).installId;
}

/// The source did not answer (admission busy, stream timeout, run cancelled by
/// an update or repair, runtime not ready). [retry] tries again.
class PausedSourceBusy extends PlaybackPaused {
  const PausedSourceBusy({
    required this.sourceName,
    required this.retry,
    this.next,
    this.installId,
    this.songId,
  });
  final String sourceName;
  final void Function() retry;
  final void Function()? next;

  /// The plugin install and its song that did not answer, when known.
  final String? installId;
  final String? songId;
}

/// The source named [sourceName] has not answered for a while; the wait goes
/// on. Told once per load, for online tracks only, and with no action.
class SourceSlow extends PlaybackNotice {
  const SourceSlow(this.sourceName);
  final String sourceName;
}

/// Playback stopped on [title]: the user asked for it, or [inRow] songs in a
/// row failed to open ([allMissing] = every one because its file is gone).
/// [next] plays on, null when no untried song is left; [retry] is set when
/// trying the same song again may help.
class StoppedAtFailure extends PlaybackPaused {
  const StoppedAtFailure(
    this.title,
    this.failure, {
    required this.inRow,
    this.allMissing = false,
    this.next,
    this.retry,
  });
  final String title;
  final PlayFailure failure;
  final int inRow;
  final bool allMissing;
  final void Function()? next;
  final void Function()? retry;
}

/// Previous at the first entry.
class FirstTrack extends PlaybackNotice {
  const FirstTrack();
}

/// Next at the last entry, or playback reached the end.
class QueueEnd extends PlaybackNotice {
  const QueueEnd();
}

/// Play with nothing queued.
class QueueEmpty extends PlaybackNotice {
  const QueueEmpty();
}

/// The player paused by itself because nothing could be heard any more (a
/// volume of 0 or a mute).
class PausedForSilence extends PlaybackNotice {
  const PausedForSilence();
}

/// The system refused audio focus; playback stays paused.
class FocusDenied extends PlaybackNotice {
  const FocusDenied();
}

/// The repeat button moved to [mode]. [undo] is set when a counted repeat or
/// "all, reshuffled" was left: it puts the mode and the remaining count back,
/// and does nothing once either changed again or the current entry changed.
class RepeatCycled extends PlaybackNotice {
  const RepeatCycled(this.mode, {this.undo});
  final RepeatMode mode;
  final Future<void> Function()? undo;
}

/// A counted repeat of [count] was dropped because the current entry changed
/// before it ran out. [apply] sets the same count on the entry that became
/// current, and does nothing once playback stops or the current entry changes
/// again.
class RepeatCountDropped extends PlaybackNotice {
  const RepeatCountDropped(this.count, {this.apply});
  final int count;
  final Future<void> Function()? apply;
}
