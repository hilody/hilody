import 'dart:async';

import 'package:kanaru/src/platform/domain/system_audio.dart';

/// A phone's media volume behind [SystemAudio], with the real quirks: a muted
/// stream reads its minimum, setting 0 mutes, unmuting a level 0 stays at 0,
/// setting above the minimum unmutes, every output keeps its own level, and
/// the native side listens only while somebody watches. Calls can be held,
/// failed and capped by a test.
class FakeSystemAudio implements SystemAudio {
  FakeSystemAudio({
    this.available = true,
    int index = 8,
    this._min = 0,
    this._max = 15,
    this._muted = false,
    this.fixed = false,
    this.mutedReportsLevel = false,
    this.silent = false,
    this.unmuteAtZeroStaysMuted = false,
    this._output = const SystemAudioOutput(kind: SystemAudioOutputKind.speaker),
  }) : _level = index;

  @override
  final bool available;
  final bool fixed;

  /// A device that reports its real level while muted (most read the minimum).
  final bool mutedReportsLevel;

  /// Unmuting a level 0 still reads muted (a phone that keeps the flag).
  final bool unmuteAtZeroStaysMuted;

  /// Never gives a state on listen (a phone that does not answer).
  final bool silent;
  int _min;
  int _max;
  int _level;
  bool _muted;
  SystemAudioOutput _output;
  final _levels = <SystemAudioOutput, ({int level, bool muted})>{};
  final _listeners = <MultiStreamController<SystemAudioState>>{};

  /// 1 while anybody listens to [watch] (the native listener), else 0; and
  /// how many times it went from 0 to 1.
  int get activeListeners => _listeners.isEmpty ? 0 : 1;
  int totalListens = 0;

  /// Every listen to [watch], also while another listener is there.
  int listenCalls = 0;

  /// Every write, in order: `set:N`, `step:N`, `mute`, `unmute`.
  final calls = <String>[];

  /// Highest level the system accepts (a cap below the maximum); null = none.
  int? cap;

  /// The next calls fail after being recorded: they change nothing and answer
  /// with the last known state, or null when [failAnswersNull].
  int failures = 0;
  bool failAnswersNull = false;

  Completer<void>? _gate;

  /// Holds every write after it is recorded until [release]. The state does
  /// not change while held.
  void hold() => _gate = Completer<void>();

  void release() {
    final gate = _gate;
    _gate = null;
    gate?.complete();
  }

  SystemAudioState get current => SystemAudioState(
    index: _muted && !mutedReportsLevel ? _min : _level,
    min: _min,
    max: _max,
    muted: _muted,
    fixed: fixed,
    output: _output,
  );

  /// A change from outside (hardware key, another app): sets the state and
  /// tells the listeners.
  void external({int? index, bool? muted}) {
    if (index != null) _level = index.clamp(_min, _max);
    if (muted != null) _muted = muted;
    _emit();
  }

  /// Another output (and maybe another range): it brings the level it had
  /// last time, else [index].
  void switchOutput(
    SystemAudioOutput output, {
    int index = 0,
    int? min,
    int? max,
  }) {
    _levels[_output] = (level: _level, muted: _muted);
    _output = output;
    if (min != null) _min = min;
    if (max != null) _max = max;
    final known = _levels[output];
    _level = (known?.level ?? index).clamp(_min, _max);
    _muted = known?.muted ?? false;
    _emit();
  }

  /// An error event on the stream.
  void emitError(Object error) {
    for (final l in _listeners.toList()) {
      l.addError(error);
    }
  }

  void _emit() {
    for (final l in _listeners.toList()) {
      l.add(current);
    }
  }

  @override
  Stream<SystemAudioState> watch() => Stream.multi((controller) {
    listenCalls++;
    if (_listeners.isEmpty) totalListens++;
    _listeners.add(controller);
    controller.onCancel = () => _listeners.remove(controller);
    // The real stream gives the state as soon as it is listened to.
    if (!silent) controller.add(current);
  });

  /// Records the call, waits while held; true when the call must fail.
  Future<bool> _enter(String call) async {
    calls.add(call);
    await _gate?.future;
    if (failures == 0) return false;
    failures--;
    return true;
  }

  SystemAudioState? get _failedAnswer => failAnswersNull ? null : current;

  int _fit(int v) => v.clamp(_min, cap == null ? _max : cap!);

  @override
  Future<SystemAudioState?> setVolume(int index) async {
    if (await _enter('set:$index')) return _failedAnswer;
    _level = _fit(index);
    _muted = _level == 0 ? true : (_level > _min ? false : _muted);
    _emit();
    return current;
  }

  @override
  Future<SystemAudioState?> step(int delta) async {
    if (await _enter('step:$delta')) return _failedAnswer;
    _muted = false;
    _level = _fit(_level + delta);
    if (_level == 0) _muted = true;
    _emit();
    return current;
  }

  @override
  Future<SystemAudioState?> setMuted(bool muted) async {
    if (await _enter(muted ? 'mute' : 'unmute')) return _failedAnswer;
    _muted = muted || (unmuteAtZeroStaysMuted && _level == 0);
    _emit();
    return current;
  }

  @override
  Future<void> showVolumePanel() async {}

  @override
  Future<bool> openOutputSwitcher() async => false;
}
