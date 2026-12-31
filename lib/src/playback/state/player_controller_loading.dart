part of 'player_controller.dart';

/// Silence this long before the ring and "loading" text appear.
const _loadingShowAfter = Duration(milliseconds: 500);

/// Silence this long before the slow-load hook runs.
const _loadingSlowAfter = Duration(seconds: 10);

/// The loading state: whether the user wants sound and the file of the
/// current entry is not making it. One function ([_updateLoading]) computes
/// the state from the controller's fields; nothing else writes `_loading`.
/// It runs after every publish and on every change of the engine's sound.
extension _Loading on PlayerController {
  /// The engine's sound changed (`core-idle`, or a position tick that proves
  /// it). Runs outside the command chain.
  void _setSounding(bool value) {
    if (_sounding == value) return;
    _sounding = value;
    _updateLoading();
    if (value) _onSoundProof();
  }

  void _updateLoading() {
    if (_disposed) return;
    final cur = _queue.currentItem;
    final wants = cur != null && _intent == PlayIntent.playing && !_atEnd;
    if (!wants) return _endLoading();
    final entry = cur.entryId;
    final ours = _loaded?.entryId == entry && !_forceReload;
    final open = ours && _loadedOk;
    // Sound of the engine's own file for this entry ends the wait. Sound
    // while the entry is not yet loaded is the old file's: the wait goes on.
    if (ours && _sounding) {
      _ldSoundedFor = entry;
      return _endLoading();
    }
    final kind = open ? LoadingKind.stalled : LoadingKind.opening;
    if (!_ldActive) {
      // Silence that grows out of music or a paused open file (data ran out,
      // a gapless change, Play on an open file) says nothing for the first
      // 0.5 s. A user's jump to something not loaded shows at once.
      _ldGrace = ours && (open || _ldSoundedFor == entry);
      _startLoadingClocks(entry);
    } else if (_ldEntry != entry) {
      // Next / Previous / a skipped failure inside one silence: the silence
      // clock goes on, the slow clock starts over, `shown` stays. A promote
      // (the engine moved on by itself) keeps the grace: its silence grew
      // out of music.
      _ldGrace = _ldGrace && _ldSoundedFor == entry;
      _ldEntry = entry;
      _armSlowClock();
    }
    _setLoading(
      _ldGrace && !_ldShown
          ? PlaybackLoading.none
          : PlaybackLoading(entryId: entry, kind: kind, shown: _ldShown),
    );
  }

  void _startLoadingClocks(int entry) {
    _ldActive = true;
    _ldShown = false;
    _ldEntry = entry;
    final serial = ++_ldSerial;
    _ldShowTimer = _homeZone.run(
      () => _loadingTimer(_loadingShowAfter, () {
        if (serial != _ldSerial || _disposed) return;
        _ldShown = true;
        _updateLoading();
      }),
    );
    _armSlowClock();
  }

  void _armSlowClock() {
    _ldSlowTimer?.cancel();
    final serial = _ldSerial;
    final entry = _ldEntry;
    _ldSlowTimer = _homeZone.run(
      () => _loadingTimer(_loadingSlowAfter, () {
        if (serial != _ldSerial || entry != _ldEntry || _disposed) return;
        _onSlowLoading(entry!);
      }),
    );
  }

  /// The wait for [entryId] lasted [_loadingSlowAfter]: a remote entry that
  /// still has no sound tells once that its source is slow. Loading goes on.
  void _onSlowLoading(int entryId) {
    final token = _loaded;
    if (token == null || token.entryId != entryId) return;
    final info = _remoteUri[token];
    if (info == null ||
        _loading.value.kind == LoadingKind.none ||
        identical(_slowToldFor, token)) {
      return;
    }
    // One notice per load: a second long silence of the same load is quiet.
    _slowToldFor = token;
    _notice(SourceSlow(info.sourceName));
  }

  /// Silence is over (or was never wanted): no clock runs, state is none.
  void _endLoading() {
    _ldSerial++;
    _ldShowTimer?.cancel();
    _ldSlowTimer?.cancel();
    _ldShowTimer = null;
    _ldSlowTimer = null;
    _ldActive = false;
    _ldShown = false;
    _ldGrace = false;
    _ldEntry = null;
    _setLoading(PlaybackLoading.none);
  }

  void _setLoading(PlaybackLoading value) {
    _loading.add(value);
    // The bars follow the published state: locked while opening.
    final seekable = !value.isOpening;
    if (_pos.value.seekable != seekable) _pos.add(_positionView());
  }

  /// The published position of the current entry at [at] (default: the last
  /// known). While the file is not open the length is the one the entry's
  /// source gave.
  PlaybackPosition _positionView({Duration? at}) => PlaybackPosition(
    entryId: _queue.currentItem?.entryId,
    position: at ?? _position,
    duration: _loadedOk ? _duration : _heldDuration,
    seekable: !_loading.value.isOpening,
  );

  // ---- pause while loading ----

  /// A pause is about to take the intent from playing: if the loading of the
  /// current remote entry is published now, remember its load, so the
  /// reconcile (after the burst of commands) stops it. The state already
  /// reads `none` by then. A load not made yet, a local file and silence
  /// still inside the first 0.5 s are left to the ordinary pause.
  void _noteLoadToStop() {
    final token = _loaded;
    final cur = _queue.currentItem;
    final published = _loading.value;
    if (token == null ||
        cur == null ||
        token.entryId != cur.entryId ||
        _forceReload ||
        !_remoteUri.containsKey(token) ||
        published.kind == LoadingKind.none ||
        published.entryId != cur.entryId) {
      return;
    }
    _stopLoadOf = token;
  }

  /// The same entry is about to load again: the listen open under [token]
  /// goes on instead of a second one starting.
  void _keepListen(EngineToken token, int entryId) {
    final length = _duration;
    if (_loadedOk && length != null) {
      _listenAs ??= (token: token, entryId: entryId, length: length);
    }
  }

  /// The reconcile's first look at the entry it keeps: when the last word was
  /// a pause over a published load, stop that load. True = nothing more to
  /// reconcile. The generation goes up first, as in `_pauseAt`: `_halt`
  /// forgets the remote entry, and a late failure of the same generation
  /// would be taken for a bad track. The focus stays (a pause for a phone
  /// call must still resume). Position and row length stay; Play loads again
  /// from there.
  Future<bool> _stopPausedLoad(Playable playable, int entryId) async {
    final token = _stopLoadOf;
    _stopLoadOf = null;
    if (token == null ||
        _intent == PlayIntent.playing ||
        token != _loaded ||
        token.entryId != entryId) {
      return false;
    }
    _keepListen(token, entryId);
    _generation++;
    _forceReload = true;
    _heldDurationMs = _duration?.inMilliseconds ?? _lengthOf(playable);
    await _halt(releaseFocus: false);
    return true;
  }
}
