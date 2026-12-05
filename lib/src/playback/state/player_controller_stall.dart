part of 'player_controller.dart';

/// No position progress for this long on a playing remote entry: ask the port
/// whether the stream was cut.
const _stallAfter = Duration(seconds: 5);

/// No progress and still no record after this long: stop waiting in silence.
/// Above the proxy's own 40 s silence budget.
const _stallGiveUp = Duration(seconds: 50);

/// A monotonic millisecond clock (immune to wall-clock jumps).
int Function() _stopwatchMs() {
  final sw = Stopwatch()..start();
  return () => sw.elapsedMilliseconds;
}

/// Watching a playing remote entry whose position stops moving: after a dead
/// cut mpv may neither re-request nor advance, and an idle mpv with no next
/// says nothing.
extension _Stall on PlayerController {
  /// The loaded remote entry is opened and playing.
  bool get _stallActive {
    final c = _loaded;
    return !_disposed &&
        c != null &&
        _remoteUri.containsKey(c) &&
        _loadedOk &&
        _enginePlaying &&
        !_forceReload;
  }

  /// Progress clock back to now at the current position (load, seek, play,
  /// resume, advance).
  void _resetProgress() {
    _progressPos = _position;
    _progressAtMs = _mono();
    _stallAskMs = _progressAtMs;
  }

  /// A position tick of the loaded file.
  void _noteProgress(Duration p) {
    if (p > _progressPos) {
      _progressPos = p;
      _progressAtMs = _mono();
      _stallAskMs = _progressAtMs;
    }
  }

  /// Starts the ticker when the entry is active; one ticker at most. Made in
  /// the home zone: this runs inside a chain task.
  void _startStallWatch() {
    if (!_stallActive || _stallTimer?.isActive == true) return;
    _stallTimer = _homeZone.run(
      () => _stallTicker(const Duration(seconds: 1), _onStallTick),
    );
  }

  void _stopStallWatch() {
    _stallTimer?.cancel();
    _stallTimer = null;
  }

  void _onStallTick() {
    if (!_stallActive) return _stopStallWatch();
    if (_stallPending) return;
    final now = _mono();
    if (now - _stallAskMs < _stallAfter.inMilliseconds) return;
    _stallAskMs = now;
    _stallPending = true;
    final token = _loaded!;
    final generation = _generation;
    _chain
        .run(() => _onStall(token, generation))
        .then<void>(
          (_) {},
          onError: (Object e) {
            // The chain closes only in dispose: a check that lost that race
            // is expected. Any error before dispose is a real failure, of
            // whatever type.
            if (_disposed) {
              _log.fine('stall check dropped: $e');
            } else {
              _log.warning('stall check failed: $e');
            }
          },
        )
        .whenComplete(() => _stallPending = false);
  }

  /// One stall check, inside the chain. A user move queued before it wins.
  Future<void> _onStall(EngineToken token, int generation) async {
    bool stale() =>
        !_stallActive || token != _loaded || generation != _generation;
    if (stale() || _mono() - _progressAtMs < _stallAfter.inMilliseconds) {
      return;
    }
    final info = _remoteUri[token];
    if (info == null) return;
    final f = await _cutOf(token, askNearEnd: true);
    if (f == null) {
      // No record: nothing changed unless the wait ran out.
      if (stale() || _mono() - _progressAtMs < _stallGiveUp.inMilliseconds) {
        return;
      }
      _dirty = true;
      _position = _furthest;
      _startAt = _furthest;
      await _pauseAt(
        token,
        RemoteFailure(
          RemoteFailureKind.busy,
          installId: info.installId,
          sourceName: info.sourceName,
        ),
      );
      _saveNow();
      return;
    }
    // What follows moves the queue or the engine: reconcile after it.
    _dirty = true;
    if (_nearEnd(info)) {
      // Cut within the margin of the end: a natural end. The bump drops the
      // late end event of the same file.
      _generation++;
      await _onEnded();
      _publish();
      _flushTrackEnds();
      return;
    }
    _log.fine('stall check acted on a cut');
    await _actOnCut(token, f);
    _publish();
    _flushTrackEnds();
  }
}
