import 'equalizer.dart';
import 'replay_gain.dart';

/// Names one load of one queue entry. [generation] increases on every
/// `load`; [handoff] increases on every `load` and every `setNext`, so two
/// loops of the same entry (repeat one) carry different tokens.
class EngineToken {
  const EngineToken({
    required this.entryId,
    required this.generation,
    required this.handoff,
  });

  final int entryId;
  final int generation;
  final int handoff;

  @override
  bool operator ==(Object other) =>
      other is EngineToken &&
      other.entryId == entryId &&
      other.generation == generation &&
      other.handoff == handoff;

  @override
  int get hashCode => Object.hash(entryId, generation, handoff);

  @override
  String toString() =>
      'EngineToken(entry $entryId, gen $generation, handoff $handoff)';
}

/// A file (or remote stream) to play and the token its events carry.
class EngineMedia {
  /// A local file at [path].
  const EngineMedia(this.token, this.path, {this.speed, this.format})
    : remote = false;

  /// A stream the app handed out: [url] is the canonical URL.
  const EngineMedia.remote(this.token, String url, {this.speed})
    : path = url,
      remote = true,
      format = null;

  final EngineToken token;

  /// File path, or the URL of a remote stream.
  final String path;
  final bool remote;

  /// Demuxer format to pin on a local [path]; null for the user's own files,
  /// which mpv probes itself.
  final String? format;

  /// Initial speed. If omitted, an adopted open keeps its latest speed and
  /// a fresh file starts at 1×. The controller supplies it for every file.
  final double? speed;

  /// What mpv is given.
  String get uri =>
      remote || path.startsWith('file://') ? path : Uri.file(path).toString();
}

sealed class EngineEvent {
  const EngineEvent();
}

/// The engine moved on to the entry that was handed over as "next".
class EngineAdvanced extends EngineEvent {
  const EngineAdvanced(this.token);
  final EngineToken token;
}

/// The entry reported its duration (it opened).
class EngineLoaded extends EngineEvent {
  const EngineLoaded(this.token, this.duration);
  final EngineToken token;
  final Duration duration;
}

/// The entry could not be played.
class EngineFailed extends EngineEvent {
  const EngineFailed(this.token, this.message, {this.code});
  final EngineToken token;
  final String message;

  /// Why a remote entry was refused before it played (`options-not-applied`,
  /// `options-timeout`); null for every other failure.
  final String? code;
}

/// The last entry reached its end and nothing was handed after it.
class EngineEnded extends EngineEvent {
  const EngineEnded(this.token);
  final EngineToken token;
}

/// A seek finished.
class EngineSeeked extends EngineEvent {
  const EngineSeeked(this.position);
  final Duration position;
}

/// The player behind the queue. It holds at most the current and the next
/// entry; the controller owns the queue and decides what plays. Commands run
/// one after another; a failing command does not block the next ones, and
/// every command is a no-op after [dispose].
abstract interface class AudioEngine {
  /// Replaces what is loaded: [current] (from [start]) and optionally [next]
  /// for a gapless advance. Starts playing only when [play] is true.
  ///
  /// For a remote [current] it returns once the open is registered: the file
  /// reaches mpv when its options are resolved, and events follow as usual.
  Future<void> load(
    EngineMedia current, {
    EngineMedia? next,
    required bool play,
    Duration start = Duration.zero,
  });

  /// Replaces the entry after the current one (null = none).
  Future<void> setNext(EngineMedia? next);

  /// Applies the ReplayGain options to what plays now and to what follows.
  /// Runs apart from the command chain, so it never waits behind a slow load;
  /// it waits for the player to be up. A failure that throws is logged, never
  /// thrown, and the same options are sent again by the next call (mpv's own
  /// error codes are not reported by media_kit).
  Future<void> setReplayGain(ReplayGainOptions options);

  /// Puts [state] on the audio of what plays now and of what follows. Runs
  /// apart from the command chain; quick successive calls are coalesced and
  /// the last one wins. A failure is logged, never thrown.
  Future<void> setEqualizer(EqualizerState state);

  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);

  /// [volume0to100] in 0..100.
  Future<void> setVolume(double volume0to100);

  /// [speed] as a multiple of normal (0.5..2), pitch kept. Updates the
  /// current file and, when given, [next] immediately, even during an open.
  /// Each new file otherwise starts at its own [EngineMedia.speed].
  Future<void> setSpeed(double speed, {double? next});

  Stream<EngineEvent> get events;
  Stream<Duration> get position;

  /// Informational: the controller's intent decides play and pause.
  Stream<bool> get playing;

  /// True while the engine makes sound now (mpv: `core-idle` is false), false
  /// while it is paused, still opening, or starved for data. Emits on change
  /// only. Apart from the command chain, so a listener never waits behind a
  /// slow load.
  Stream<bool> get sounding;

  Future<void> dispose();
}
