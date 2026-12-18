part of 'player_controller.dart';

extension _Speeds on PlayerController {
  double _speedOf(TrackId? track) => _ownSpeeds[track] ?? _speed;
  double get _activeSpeed => _speedOf(_queue.currentItem?.trackId);

  Future<void> _restoreSpeeds() async {
    try {
      _ownSpeeds.addAll(await _songSpeeds.loadAll());
    } on Object catch (e) {
      _log.warning('song speeds not loaded: ${e.runtimeType}');
    }
  }

  Future<void> _applySpeed(double speed, {int? forEntry}) async {
    final current = _queue.currentItem;
    if (forEntry != null && current?.entryId != forEntry) return;
    if (current != null && _ownSpeeds.containsKey(current.trackId)) {
      _keepSpeed(current.trackId, speed);
    } else {
      _speed = speed;
      _writeSetting(speedSetting, speed);
    }
    await _sendSpeed();
  }

  Future<void> _toggleSongSpeed(
    TrackId track,
    bool on,
    double? restoreGeneral,
  ) async {
    if (_queue.currentItem?.trackId != track) return;
    _keepSpeed(track, on ? _activeSpeed : null);
    if (on && restoreGeneral != null && restoreGeneral != _speed) {
      _speed = restoreGeneral;
      _writeSetting(speedSetting, _speed);
    }
    await _sendSpeed();
  }

  /// A general setting change can affect just the handed-over song. Ignore
  /// echoes of our own writes and read again inside the chain after a burst.
  void _onSpeedSetting(String key) {
    if (_disposed ||
        key != speedSetting.key ||
        readSetting(_settings, speedSetting) == _speed) {
      return;
    }
    unawaited(
      _cmd(
        () async {
          _speed = readSetting(_settings, speedSetting);
          await _sendSpeed();
        },
        reconcile: false,
        keepsSleepFade: true,
      ),
    );
  }

  Future<void> _sendSpeed({TrackId? following}) async {
    if (_abandoned) return;
    final next = _handedNext == null ? following : _handedTrack;
    try {
      await _engine?.setSpeed(
        _activeSpeed,
        next: next == null ? null : _speedOf(next),
      );
    } on Object catch (e, st) {
      _log.warning('speed failed: ${e.runtimeType}', null, st);
    }
  }

  /// Update every occurrence immediately. The database runs separately so a
  /// slow write never holds up a pause. A null overwrites a pending set.
  void _keepSpeed(TrackId id, double? speed) {
    if (speed == null) {
      _ownSpeeds.remove(id);
    } else {
      _ownSpeeds[id] = speed;
    }
    _pendingSpeeds[id] = speed;
    _writingSpeeds ??= Future<void>(_drainSpeeds);
  }

  Future<void> _drainSpeeds() async {
    try {
      while (_pendingSpeeds.isNotEmpty) {
        if (_abandoned) break;
        final id = _pendingSpeeds.keys.first;
        final value = _pendingSpeeds.remove(id);
        try {
          final ok = value == null
              ? await _songSpeeds.clear(id)
              : await _songSpeeds.set(id, value);
          if (!ok) _log.warning('song speed not saved');
        } on Object catch (e) {
          _log.warning('song speed write failed: ${e.runtimeType}');
        }
      }
    } finally {
      _writingSpeeds = null;
    }
  }
}
