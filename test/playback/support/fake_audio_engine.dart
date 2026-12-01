import 'dart:async';

import 'package:kanaru/src/playback/data/load_failure_guard.dart';
import 'package:kanaru/src/playback/domain/audio_engine.dart';
import 'package:kanaru/src/playback/domain/replay_gain.dart';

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
    loads.add(current);
    nexts.add(next);
    if (current.remote) remoteLoads++;
    if (next?.remote ?? false) remoteNexts++;
    lastStart = start;
    lastLoadPlay = play;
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
    nexts.add(next);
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

  @override
  Future<void> play() async => commands.add('play');

  @override
  Future<void> pause() async {
    commands.add('pause');
    await pauseGate;
    final error = pauseError;
    if (error != null) throw error;
  }

  @override
  Future<void> stop() async => commands.add('stop');

  @override
  Future<void> seek(Duration position) async {
    commands.add('seek:${position.inMilliseconds}');
    await seekGate;
  }

  @override
  Future<void> setVolume(double volume0to100) async {
    commands.add('volume:${volume0to100.round()}');
    await volumeGate;
  }

  @override
  Stream<EngineEvent> get events => _events.stream;

  @override
  Stream<Duration> get position => _position.stream;

  @override
  Stream<bool> get playing => _playing.stream;

  @override
  Future<void> dispose() async {
    disposed = true;
    await _events.close();
    await _position.close();
    await _playing.close();
  }
}
