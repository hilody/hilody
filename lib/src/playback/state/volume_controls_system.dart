part of 'volume_controls.dart';

/// Commands on the phone's volume. With a state known, set and step are both
/// "set level N", counted from the shown value and clamped; the last one wins
/// while a call runs.
mixin _SystemCommands on _VolumeCore {
  Future<void> _setSystem(int value) => _withState(
    (s) => _level(s, value.clamp(s.min, s.max)),
    () => _submit(null, SetLevel(value)),
  );

  Future<void> _stepSystem(int sign) => _withState((s) {
    final now = _systemNow(s);
    final base = now.muted
        ? (_remembered?.level ?? systemFallbackLevel(s.min, s.max))
        : now.value;
    return _level(
      s,
      (base + sign * systemStepOf(s.min, s.max)).clamp(s.min, s.max),
    );
  }, () => _submit(null, StepBy(sign)));

  Future<void> _muteSystem() => _withState((s) {
    final now = _systemNow(s);
    if (!now.muted) {
      // The level on screen is the one to come back to, sent or not.
      if (now.value > 0) _remember(s, now.value);
      return _submit(_wanted(s.min, true), const SetMuted(true));
    }
    // The phone knows the level of its output: unmute natively. A stream
    // still at 0 or muted afterwards gets the remembered level (else a third
    // of the range) when the answer comes.
    final level = _remembered?.level ?? systemFallbackLevel(s.min, s.max);
    return _submit(_wanted(level, false), const SetMuted(false));
  }, () => _submit(null, const SetMuted(true)));

  VolumeWanted _wanted(int value, bool muted) =>
      (mode: VolumeMode.system, value: value, muted: muted, before: null);

  ({int value, bool muted}) _systemNow(SystemAudioState s) {
    final w = state.wanted;
    final mine = w?.mode == VolumeMode.system ? w : null;
    final value = mine?.value ?? s.index;
    return (value: value, muted: (mine?.muted ?? s.muted) || value == 0);
  }

  /// Sends level [v] (inside the range) and remembers it when audible.
  Future<void> _level(SystemAudioState s, int v) {
    final now = _systemNow(s);
    final muted = v > s.min ? false : (v == 0 ? true : now.muted);
    if (v > 0 && !muted) _remember(s, v);
    return _submit(_wanted(v, muted), SetLevel(v));
  }

  /// Runs [run] on the known state, reading one first when there is none (a
  /// key with no volume control on screen). [bare] is the one native call
  /// that is left when no state can be read.
  Future<void> _withState(
    Future<void> Function(SystemAudioState s) run,
    Future<void> Function() bare,
  ) async {
    var s = state.system;
    if (s == null) {
      s = await (_reading ??= _readState().whenComplete(() => _reading = null));
      if (!ref.mounted) return;
      if (!_inSystemMode) {
        // The read belongs to the mode that has gone: keep nothing of it.
        _dropSystemIfUnwatched();
        return;
      }
      s = state.system ?? s;
      if (s == null) return bare();
    }
    if (s.fixed) {
      _dropSystemIfUnwatched();
      return;
    }
    return run(s);
  }

  /// Listens once for the state the stream gives on listen, for at most
  /// [volumeStateReadLimit]; the listener goes away when the read ends, times
  /// out or the facade is disposed.
  Future<SystemAudioState?> _readState() {
    final done = Completer<SystemAudioState?>();
    StreamSubscription<SystemAudioState>? sub;
    Timer? timer;
    void finish(SystemAudioState? s) {
      if (done.isCompleted) return;
      timer?.cancel();
      unawaited(sub?.cancel());
      _cancelRead = null;
      if (s != null && ref.mounted) observe(s);
      done.complete(s);
    }

    timer = Timer(volumeStateReadLimit, () {
      _log.warning('reading the system volume timed out');
      finish(null);
    });
    sub = ref
        .read(systemAudioProvider)
        .watch()
        .listen(
          finish,
          onError: (Object e) {
            _log.warning('reading the system volume failed: ${e.runtimeType}');
            finish(null);
          },
          onDone: () => finish(null),
        );
    _cancelRead = () => finish(null);
    return done.future;
  }

  Future<void> _submit(VolumeWanted? wanted, VolumeWrite write) {
    _endSleepFade();
    if (wanted != null) state = (system: state.system, wanted: wanted);
    return _writer.submit(write);
  }

  /// Only a follow-up comes out of an answer; the wanted value changes only
  /// when the writer takes it (nothing newer is waiting).
  VolumeWrite? _onSystemReply(SystemAudioState? reply, VolumeWrite sent) {
    if (!ref.mounted || reply == null || !_inSystemMode) return null;
    observe(reply);
    if (_writer.hasQueued) return null;
    // Unmuting a stream that was set to 0 stays at 0 (or still reads muted):
    // go to the remembered level, else a third of the range.
    if (sent is SetMuted && !sent.muted && (reply.muted || reply.index <= 0)) {
      final level =
          (_remembered?.level ?? systemFallbackLevel(reply.min, reply.max))
              .clamp(reply.min, reply.max);
      _remember(reply, level);
      state = (system: state.system, wanted: _wanted(level, false));
      return SetLevel(level);
    }
    return null;
  }

  /// After the last reply the view shows what the system says.
  void _onSystemIdle() {
    _clearWanted(VolumeMode.system);
    // What the system settled on (it may have capped the level) is the level.
    final s = state.system;
    if (s != null) _rememberSeen(s);
    _dropSystemIfUnwatched();
  }
}
