import 'dart:async';

import 'package:hilody/src/playback/data/load_failure_guard.dart';
import 'package:hilody/src/playback/domain/equalizer.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/replay_gain.dart';

/// A scripted [AudioEngine]: records every command, and a test pushes events
/// with [emit]. [loadGate] lets a test hold a `load` open.
class FakeAudioEngine implements AudioEngine {
  final List<String> commands = [];
  final List<EngineMedia> loads = [];
  final List<EngineMedia?> nexts = [];
  Duration? lastStart;
  bool lastLoadPlay = false;
  bool disposed = false;
  Future<void>? loadGate;

  /// Holds `seek` open, so a test can emit ticks while a seek is in flight.
  Future<void>? seekGate;

  /// Hold `pause` / `setVolume` open (the call is recorded first).
  Future<void>? pauseGate;
  Future<void>? volumeGate;

  /// The next this many `setVolume` calls throw, after recording the call.
  int volumeFailures = 0;

  /// Runs inside `setNext`, after the call is recorded (a test fires a timer
  /// in the middle of a reconcile with it).
  void Function()? onSetNext;

  /// When set, `pause` throws it after recording the call.
  Object? pauseError;

  /// When set, `load` throws it after recording the call, the way an engine
  /// whose open fails does; the failure is reported through the same guard
  /// the real engine uses.
  Object? loadError;

  /// Remote media given to `load` (as current) and to `load` / `setNext` (as
  /// next).
  int remoteLoads = 0;
  int remoteNexts = 0;

  /// Every remote `load` fails at once, the way mpv reports a refused entry:
  /// `EngineFailed(current)`, then `EngineAdvanced(next)` and, when the next
  /// is remote too, its failure (all back to back, as one tracker snapshot).
  bool failEveryRemoteLoad = false;
  String? failCode;
  final _events = StreamController<EngineEvent>.broadcast();
  final _position = StreamController<Duration>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final _sounding = StreamController<bool>.broadcast();
  bool _isSounding = false;

  /// While true, playing makes no sound (a stream that has not given its
  /// first byte); a test ends it with [setSounding] or by clearing the flag
  /// and calling `play` again.
  bool holdSound = false;

  /// While true, `pause` reports no silence: the `core-idle` change a quick
  /// pause and play pair can leave out (measured on mpv 0.41), so the
  /// controller gets no sounding event when the engine resumes.
  bool keepSoundOnPause = false;

  /// While true, silence is never reported (`pause`, `stop`, `load` leave the
  /// flag alone): an engine that says "sounding" all the time.
  bool soundAlways = false;

  /// Reports sound by hand, the way mpv's `core-idle` flips. Emits on change.
  void setSounding(bool v) {
    if (soundAlways && !v) return;
    if (v == _isSounding) return;
    _isSounding = v;
    if (!_sounding.isClosed) _sounding.add(v);
  }

  void emit(EngineEvent e) => _events.add(e);
  void tickPosition(Duration d) => _position.add(d);

  @override
  Future<void> load(
    EngineMedia current, {
    EngineMedia? next,
    required bool play,
    Duration start = Duration.zero,
  }) async {
    commands.add('load');
    speedAtLoad.add(speeds.isEmpty ? null : speeds.last);
    heardSpeed = current.speed ?? 1;
    nextSpeed = next?.speed;
    loads.add(current);
    nexts.add(next);
    if (current.remote) remoteLoads++;
    if (next?.remote ?? false) remoteNexts++;
    lastStart = start;
    lastLoadPlay = play;
    setSounding(false);
    await guardLoad(
      current: current,
      emit: _events.add,
      onFailed: () {},
      body: () async {
        await loadGate;
        final error = loadError;
        if (error != null) throw error;
      },
    );
    if (play && !holdSound && loadError == null) setSounding(true);
    if (failEveryRemoteLoad && current.remote) {
      emit(EngineFailed(current.token, 'open failed', code: failCode));
      if (next != null) {
        emit(EngineAdvanced(next.token));
        if (next.remote) {
          emit(EngineFailed(next.token, 'open failed', code: failCode));
        }
      }
    }
  }

  /// What one snapshot of the playlist tracker can carry: [current] failed
  /// and mpv already moved on to [next], which then opens ([nextFails] false)
  /// or fails.
  void emitFailedThenAdvanced(
    EngineToken current,
    EngineToken next, {
    String? code,
    bool nextFails = false,
  }) {
    emit(EngineFailed(current, 'open failed', code: code));
    emit(EngineAdvanced(next));
    emit(
      nextFails
          ? EngineFailed(next, 'open failed', code: code)
          : EngineLoaded(next, const Duration(seconds: 100)),
    );
  }

  @override
  Future<void> setNext(EngineMedia? next) async {
    commands.add('setNext');
    nextSpeed = next?.speed;
    nexts.add(next);
    onSetNext?.call();
    if (next?.remote ?? false) remoteNexts++;
  }

  /// Every `setReplayGain` call, in order. Kept apart from [commands]: it is
  /// not part of the command chain.
  final List<ReplayGainOptions> replayGains = [];

  /// Holds `setReplayGain` open; a test completes it to let the call finish.
  Future<void>? replayGainGate;

  /// When set, `setReplayGain` throws it after recording the call.
  Object? replayGainError;

  @override
  Future<void> setReplayGain(ReplayGainOptions options) async {
    replayGains.add(options);
    await replayGainGate;
    final error = replayGainError;
    if (error != null) throw error;
  }

  /// Every `setEqualizer` call, in order; not part of the command chain.
  final List<EqualizerState> equalizers = [];

  @override
  Future<void> setEqualizer(EqualizerState state) async =>
      equalizers.add(state);

  @override
  Future<void> play() async {
    commands.add('play');
    if (!holdSound) setSounding(true);
  }

  @override
  Future<void> pause() async {
    commands.add('pause');
    if (!keepSoundOnPause) setSounding(false);
    await pauseGate;
    final error = pauseError;
    if (error != null) throw error;
  }

  @override
  Future<void> stop() async {
    commands.add('stop');
    setSounding(false);
  }

  @override
  Future<void> seek(Duration position) async {
    commands.add('seek:${position.inMilliseconds}');
    await seekGate;
  }

  @override
  Future<void> setVolume(double volume0to100) async {
    commands.add('volume:${volume0to100.round()}');
    await volumeGate;
    if (volumeFailures > 0) {
      volumeFailures--;
      throw StateError('volume failed');
    }
  }

  /// Every `setSpeed` call, in order. Kept apart from [commands] so the
  /// lists that prove the engine calls of a plain play stay as they were.
  final List<double> speeds = [];
  final List<double?> followingSpeeds = [];
  double? heardSpeed;
  double? nextSpeed;

  /// The speed the engine had when each `load` came (null = none sent yet).
  final List<double?> speedAtLoad = [];

  /// Holds `setSpeed` open; the call is recorded first.
  Future<void>? speedGate;

  /// The next this many `setSpeed` calls throw, after recording the call.
  int speedFailures = 0;

  @override
  Future<void> setSpeed(double speed, {double? next}) async {
    speeds.add(speed);
    followingSpeeds.add(next);
    heardSpeed = speed;
    if (next != null) nextSpeed = next;
    await speedGate;
    if (speedFailures > 0) {
      speedFailures--;
      throw StateError('speed failed');
    }
  }

  @override
  Stream<EngineEvent> get events => _events.stream;

  @override
  Stream<Duration> get position => _position.stream;

  @override
  Stream<bool> get playing => _playing.stream;

  @override
  Stream<bool> get sounding => _sounding.stream;

  @override
  Future<void> dispose() async {
    disposed = true;
    await _sounding.close();
    await _events.close();
    await _position.close();
    await _playing.close();
  }
}
