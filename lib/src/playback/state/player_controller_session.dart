part of 'player_controller.dart';

/// Session persistence: restore at launch, position saves, listens and the
/// exit flush.
extension _Session on PlayerController {
  /// First task of the chain: puts the saved queue back, paused, and lets the
  /// next reconcile load the current entry at the saved position. Nothing is
  /// written; the restored state stays frozen until the file loads or the
  /// user acts.
  Future<void> _restore() async {
    if (_abandoned) return;
    _volume = readSetting(_settings, volumeSetting);
    _ownVolume = readSetting(_settings, ownVolumeSetting);
    _speed = readSetting(_settings, speedSetting);
    await _restoreSpeeds();
    if (_abandoned) return;
    _volumeBeforeMute = _volume == 0
        ? readSetting(_settings, volumeBeforeMuteSetting)
        : null;
    final session = await loadSession(repo: _repo, settings: _settings);
    if (_abandoned) return;
    if (session == null) {
      // Nothing to put back, but shuffle and repeat are the user's modes.
      _queue = emptyQueueWithModes(_settings);
      if (readSetting(_settings, repeatCountSetting) != 0) {
        _writeSetting(repeatCountSetting, 0);
      }
      _thaw();
      _publish();
      return;
    }
    _queue = session.queue;
    _repeatTimes = session.repeatTimes;
    _repeatEntry = _queue.currentItem?.entryId;
    _context = session.context;
    _position = session.position;
    _startAt = session.position;
    _intent = PlayIntent.paused;
    _savedCurrent = _queue.currentItem?.entryId;
    _savedRun = _queue.playNextRunIds.toList();
    _forceReload = true;
    _dirty = true;
    _publish();
  }

  /// The user did something that makes the session theirs: persistence and
  /// skipping of unplayable entries may start.
  void _thaw() {
    if (!_abandoned) restoring = false;
  }

  /// Position write right away (pause, seek, track change, stop).
  void _saveNow() => _saver.save(_position);

  /// Tells the listen recorder what is playing. Called on every tick and
  /// every published change; synchronous and cheap.
  void _observeListen() {
    if (_disposed) return;
    final token = _loaded;
    final cur = _queue.currentItem;
    final held = _listenAs;
    if (held != null &&
        (cur?.entryId != held.entryId ||
            _atEnd ||
            _intent == PlayIntent.stopped)) {
      _listenAs = null;
    }
    final kept = _listenAs;
    if (kept != null && cur != null) {
      // A pause stopped the load of this entry: the listen goes on under its
      // old token and length, paused while the engine is empty or reopening.
      _listens.observe(
        ListenObservation(
          token: kept.token,
          trackId: cur.trackId,
          context: _context,
          position: _position,
          length: kept.length,
          speed: _activeSpeed,
          playing: _loadedOk && _intent == PlayIntent.playing && _enginePlaying,
        ),
      );
      return;
    }
    final length = _duration;
    if (token == null ||
        !_loadedOk ||
        cur == null ||
        length == null ||
        token.entryId != cur.entryId) {
      _listens.observe(null);
      return;
    }
    _listens.observe(
      ListenObservation(
        token: token,
        trackId: cur.trackId,
        context: _context,
        position: _position,
        length: length,
        speed: _activeSpeed,
        playing: _intent == PlayIntent.playing && _enginePlaying,
      ),
    );
  }
}
