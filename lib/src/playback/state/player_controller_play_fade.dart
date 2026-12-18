part of 'player_controller.dart';

/// How often a play or pause ramp sends a new level.
const _playFadeTick = Duration(milliseconds: 25);

/// Clock time kept free before the end of the song. mpv has already written
/// the last samples to its audio buffer, so it moves on to the next entry
/// some 300 to 380 ms of clock time before the song is heard to its end
/// (measured on mpv 0.41 with a null output, at 0.5x to 2x, position ticks
/// every 100 ms). On Android 13 with the speaker it was up to 650 ms, counted
/// from the app's own position, so the age of the last tick (ticks come every
/// 250 ms there) is already in it. The rest is headroom for the 25 ms ramp
/// step and for an output with more delay; Bluetooth is not measured. A
/// fade-out must be over before that, or the player rests on the next song.
const _mpvAdvanceLead = Duration(milliseconds: 1000);

/// A fade shorter than this is not made: the change happens at once.
const _shortestFade = Duration(milliseconds: 50);

/// After Play at level 0, the wait for proof of sound this long before the
/// fallback looks at the engine.
const _fadeInFallback = Duration(seconds: 2);

/// The fallback gives up on a file that never opens after this long in total
/// and gives the level back without a ramp.
const _fadeInGiveUp = Duration(seconds: 10);

/// Where the play / pause fade is.
///
/// | state | meaning | `_playGain` |
/// |---|---|---|
/// | `off` | no fade | 1 |
/// | `armed` | Play asked for a fade-in; the engine has not been told yet | 1 |
/// | `waiting` | level 0 sent, no proof of sound yet | 0 |
/// | `fadingIn` | ramp up | 0 to 1 |
/// | `fadingOut` | a user's pause waits for the ramp down | to 0 |
enum _PlayFade { off, armed, waiting, fadingIn, fadingOut }

/// The play / pause fade: the third factor of the engine level.
///
/// The engine gets `_baseVolume * _gain * _playGain` from one getter,
/// [_outVolume]; no ramp computes a level of its own and none writes the
/// user's volume setting. Gain below 1 exists only in `waiting`, `fadingIn`
/// and `fadingOut`, and [_settlePlayFade] is the only way out of them: it
/// leaves the engine at base times the sleep gain. Every `waiting` has a live
/// fallback timer, so no missing report of the engine can leave a song silent.
///
/// Every engine call goes through the command chain. Timers are made in the
/// home zone, outside the chain's tasks, and carry the generation they were
/// made for: a timer or a queued step of an older fade does nothing.
extension _PlayFadeOps on PlayerController {
  /// The level the app owns: 100 where the platform has a system volume and
  /// the own level is off, else the user's level. `_volume` itself never
  /// changes with the mode, so the own level is remembered.
  int get _baseVolume => _systemVolume && !_ownVolume ? 100 : _volume;

  /// What every engine volume call sends.
  double get _outVolume => _baseVolume * _gain * _playGain;

  // ---- asking for a fade ----

  /// Play asked by the user, after the intent was not playing: arms the
  /// fade-in, or turns a fade-out that runs around.
  void _armPlayFade() {
    _fadeOutAsked = false;
    final inMs = readSetting(_settings, fadeInMsSetting);
    switch (_playFade) {
      case _PlayFade.fadingOut:
        _turnToFadeIn(inMs);
      case _PlayFade.off:
        if (inMs > 0) _playFade = _PlayFade.armed;
      case _PlayFade.armed || _PlayFade.waiting || _PlayFade.fadingIn:
        break;
    }
  }

  /// An armed fade-in that was never sent to the engine goes away.
  void _disarmPlayFade() {
    if (_playFade == _PlayFade.armed) _playFade = _PlayFade.off;
  }

  /// Play during a fade-out: the engine never paused, so the ramp turns
  /// around from where it is, over the matching share of the length. Nothing
  /// to ramp (fade-in Off, or almost at full level) gives the level back.
  void _turnToFadeIn(int inMs) {
    final lengthMs = (inMs * (1 - _playGain)).round();
    if (lengthMs < _shortestFade.inMilliseconds) {
      _endPlayFadeDeferred();
    } else {
      _startRamp(_PlayFade.fadingIn, to: 1, lengthMs: lengthMs);
    }
    // The engine plays on and the stall watch sleeps while a fade-out runs.
    _startStallWatch();
  }

  // ---- reconcile hooks ----

  /// The reconcile sends the armed fade-in to the engine: level 0 first, the
  /// sound forgotten (a pause and play a moment apart can leave no change of
  /// the engine's sound at all, and an unchanged value would never count as
  /// proof), then the wait with its fallback timer. A level that cannot be
  /// sent leaves the song to start at the normal level.
  Future<void> _enterWaiting(AudioEngine engine) async {
    _cancelPlayTimers();
    _playGain = 0;
    _playFade = _PlayFade.waiting;
    _playWaitFires = 0;
    _sounding = false;
    try {
      await engine.setVolume(_outVolume);
    } on Object catch (e, st) {
      _log.warning('fade-in volume failed: ${e.runtimeType}', null, st);
      _cancelPlayTimers();
      _playFade = _PlayFade.off;
      _playGain = 1;
      return;
    }
    _armWaitTimer();
  }

  /// The pause branch of the reconcile: the engine plays this entry and the
  /// intent says paused. A ramp that already runs ends in the pause by itself.
  Future<void> _pauseEngine(AudioEngine engine) async {
    if (_playFade == _PlayFade.fadingOut) return;
    final asked = _fadeOutAsked;
    _fadeOutAsked = false;
    if (asked && _startFadeOut()) return;
    // Plain pause: the level comes back after it (the reconcile restores).
    _endPlayFadeDeferred();
    _enginePlaying = false;
    try {
      await engine.pause();
    } on Object {
      // Still playing as far as the engine is concerned: retried later.
      _enginePlaying = true;
      rethrow;
    }
  }

  /// Starts the ramp down for a user's pause when the song is open and
  /// sounding. A silent song (opening, no proof of sound yet) is paused at
  /// once instead, so a slow stream cannot start sounding after Pause. The
  /// length is the setting times the level there is now, and it ends
  /// [_mpvAdvanceLead] of clock time before the end of the song; under
  /// [_shortestFade] there is no ramp.
  bool _startFadeOut() {
    if (!_loadedOk || !_sounding || _playFade == _PlayFade.waiting) {
      return false;
    }
    // The sleep fade's level is taken over, so the level only goes down.
    final carried = _sleepGainEnded;
    final startGain = _playGain * carried;
    var lengthMs = (readSetting(_settings, fadeOutMsSetting) * startGain)
        .round();
    final total = _duration;
    if (total != null && total > Duration.zero) {
      // The song's time left runs out [_activeSpeed] times faster than the clock;
      // the lead is clock time.
      final leftMs =
          ((total - _position).inMilliseconds / _activeSpeed).floor() -
          _mpvAdvanceLead.inMilliseconds;
      if (leftMs < lengthMs) lengthMs = leftMs;
    }
    if (lengthMs < _shortestFade.inMilliseconds) return false;
    _playGain = startGain;
    _sleepGainEnded = 1;
    // The engine is already at the sleep fade's level: nothing to restore.
    if (carried < 1) _restoreVolumePending = false;
    _startRamp(_PlayFade.fadingOut, to: 0, lengthMs: lengthMs);
    _stopStallWatch();
    return true;
  }

  // ---- ramps ----

  void _startRamp(
    _PlayFade state, {
    required double to,
    required int lengthMs,
    int? startMs,
  }) {
    // A task queued before dispose may still run: it makes no timer.
    if (_disposed) return;
    _playTimer?.cancel();
    _playWaitTimer?.cancel();
    _playWaitTimer = null;
    final gen = ++_playGen;
    _playFade = state;
    _playFromGain = _playGain;
    _playToGain = to;
    _playFromMs = startMs ?? _mono();
    _playLengthMs = max(1, lengthMs);
    // Made in the home zone: a callback made inside a task could fire while
    // that task still runs and call the chain.
    _playTimer = _homeZone.run(
      () => _periodic(_playFadeTick, () => _onPlayTick(gen)),
    );
  }

  void _cancelPlayTimers() {
    _playGen++;
    _playTimer?.cancel();
    _playTimer = null;
    _playWaitTimer?.cancel();
    _playWaitTimer = null;
  }

  /// One tick of the ramp timer. At most one step waits in the chain: a tick
  /// that finds one queued is dropped, the clock carries the level anyway.
  void _onPlayTick(int gen) {
    if (_disposed || gen != _playGen || _playStepQueued) return;
    _playStepQueued = true;
    _chain
        .run(() => _playStep(gen))
        .then<void>(
          (_) {},
          onError: (Object e) => _log.fine('play fade step: $e'),
        )
        .whenComplete(() => _playStepQueued = false);
  }

  /// One ramp step. The level comes from the clock, so a step that waited
  /// behind a slow task jumps to the right place.
  Future<void> _playStep(int gen) async {
    if (_disposed || gen != _playGen) return;
    final state = _playFade;
    if (state != _PlayFade.fadingIn && state != _PlayFade.fadingOut) return;
    // The data ran out while fading out: nothing is left to fade.
    if (state == _PlayFade.fadingOut && !_sounding) return _finishFadeOut();
    final t = ((_mono() - _playFromMs) / _playLengthMs).clamp(0.0, 1.0);
    _playGain = _playFromGain + (_playToGain - _playFromGain) * t;
    if (t >= 1) {
      if (state == _PlayFade.fadingOut) return _finishFadeOut();
      _cancelPlayTimers();
      _playFade = _PlayFade.off;
      _playGain = 1;
    }
    try {
      await _engine?.setVolume(_outVolume);
    } on Object catch (e, st) {
      _log.warning('fade volume failed: ${e.runtimeType}', null, st);
      // The last step failed: nothing else would send the level again.
      if (_playFade == _PlayFade.off) {
        _restoreVolumePending = true;
        _dirty = true;
      }
    }
  }

  /// The ramp down is over (or the data ran out): the engine pauses, the
  /// level comes back, and the position is saved and announced again, since
  /// the session bridge would otherwise keep one up to a second old.
  Future<void> _finishFadeOut() async {
    _cancelPlayTimers();
    _playFade = _PlayFade.off;
    _playGain = 1;
    _enginePlaying = false;
    try {
      await _engine?.pause();
    } on Object catch (e, st) {
      if (_abandoned) return;
      // Still playing as far as the engine is concerned: the next reconcile
      // pauses again, and only then the level comes back. Until then the
      // engine stays silent, as after a plain pause that failed.
      _log.warning('pause after the fade failed: ${e.runtimeType}', null, st);
      _enginePlaying = true;
      _restoreVolumePending = true;
      _dirty = true;
      return;
    }
    if (_abandoned) return;
    _restoreVolumePending = true;
    await _restoreVolume();
    if (_abandoned) return;
    _saveNow();
    if (!_seekCtrl.isClosed) _seekCtrl.add(_position);
    _publish();
  }

  // ---- fade-in: waiting for sound ----

  /// The engine reported sound, or a position tick proved it. Runs outside
  /// the chain; the ramp starts inside it, with the time of the proof.
  void _onSoundProof() {
    if (_disposed || _playFade != _PlayFade.waiting) return;
    final gen = _playGen;
    final at = _mono();
    _chain
        .run(() => _startFadeIn(gen, at))
        .then<void>(
          (_) {},
          onError: (Object e) => _log.fine('fade-in start: $e'),
        );
  }

  /// Starts the ramp up. Does nothing when this wait is over or was replaced.
  Future<void> _startFadeIn(int gen, int startMs) async {
    if (_disposed || gen != _playGen || _playFade != _PlayFade.waiting) return;
    final ms = readSetting(_settings, fadeInMsSetting);
    if (ms < _shortestFade.inMilliseconds) return _settlePlayFade();
    _startRamp(_PlayFade.fadingIn, to: 1, lengthMs: ms, startMs: startMs);
  }

  void _armWaitTimer() {
    if (_disposed) return;
    final gen = _playGen;
    _playWaitTimer?.cancel();
    _playWaitTimer = _homeZone.run(
      () => _oneShot(_fadeInFallback, () => _onWaitFallback(gen)),
    );
  }

  void _onWaitFallback(int gen) {
    if (_disposed || gen != _playGen || _playFade != _PlayFade.waiting) return;
    _chain
        .run(() => _waitFallback(gen))
        .then<void>(
          (_) {},
          onError: (Object e) => _log.fine('fade-in fallback: $e'),
        );
  }

  /// The wait for proof of sound lasted [_fadeInFallback]. An open file the
  /// engine plays is audible whatever it reported: the ramp starts. A file
  /// still opening is waited for again, up to [_fadeInGiveUp] in total, then
  /// the level comes back without a ramp (a file that plays without ever
  /// reporting a length looks like "still opening" for ever).
  Future<void> _waitFallback(int gen) async {
    if (_disposed || gen != _playGen || _playFade != _PlayFade.waiting) return;
    if (_loadedOk && _enginePlaying) {
      return _startFadeIn(gen, _mono());
    }
    _playWaitFires++;
    if (_fadeInFallback * _playWaitFires >= _fadeInGiveUp) {
      return _settlePlayFade();
    }
    _armWaitTimer();
  }

  // ---- ways out ----

  /// The one way out of every fade: a fade-out waiting for its pause pauses
  /// the engine now, the timers go, the state is `off`, the gain 1 and the
  /// engine gets its level (base times the sleep gain). A pause that fails
  /// leaves the level low and the retry to the next reconcile, as a plain
  /// pause does.
  Future<void> _settlePlayFade() async {
    _fadeOutAsked = false;
    final state = _playFade;
    if (state == _PlayFade.off) return;
    final lowered = _playGain < 1;
    _cancelPlayTimers();
    _playFade = _PlayFade.off;
    _playGain = 1;
    if (state == _PlayFade.fadingOut) {
      _enginePlaying = false;
      try {
        await _engine?.pause();
      } on Object catch (e, st) {
        if (_abandoned) return;
        _log.warning('pause on settle failed: ${e.runtimeType}', null, st);
        _enginePlaying = true;
        _restoreVolumePending = true;
        _dirty = true;
        return;
      }
      if (_abandoned) return;
    }
    if (lowered) {
      _restoreVolumePending = true;
      await _restoreVolume();
    }
  }

  /// The way out before the engine is emptied (stop, halt): a fade-out still
  /// pauses the engine and sends the level, any other fade only resets its
  /// state and leaves the level low, so the old song is never heard at full
  /// level before it goes. The reconcile restores the level after its work.
  Future<void> _settleForStop() async {
    if (_playFade == _PlayFade.fadingOut) return _settlePlayFade();
    _endPlayFadeDeferred();
  }

  /// [_settlePlayFade] for a command whose own engine work comes next (a
  /// pause): the state and gain are reset now and the level is restored by
  /// the reconcile after that work.
  void _endPlayFadeDeferred() {
    final lowered = _playGain < 1;
    _cancelPlayTimers();
    _playFade = _PlayFade.off;
    _playGain = 1;
    _fadeOutAsked = false;
    if (lowered) _restoreVolumePending = true;
  }
}
