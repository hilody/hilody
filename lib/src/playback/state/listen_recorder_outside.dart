part of 'listen_recorder.dart';

/// Listens made elsewhere, and the cleared ranges that refuse them.
///
/// They never touch the open listen of the player. A listen can arrive days
/// after it happened, so every clear is remembered for [outsideListenMaxAge]:
/// a listen that started inside a cleared range stays deleted.
extension _OutsideRecording on ListenRecorder {
  Future<bool> _record(TrackId id, int playedAt, Duration listened) async {
    if (_closed || _closing != null) return false;
    return _chain.run(() async {
      final now = _wall();
      if (!_history() || now - playedAt > outsideListenMaxAge.inMilliseconds) {
        return false;
      }
      final cleared = _clearedRanges().any(
        (r) => boundsCover((from: r.from, to: r.to), playedAt),
      );
      if (cleared) return false;
      final track = await _trackOf(id);
      if (track == null) return false;
      final ms = track.durationMs;
      final length = ms == null || ms <= 0 ? null : Duration(milliseconds: ms);
      if (!qualifiesAsListen(listened, length, _rule())) return false;
      await _writer.insertListen(
        trackId: id,
        playedAt: playedAt,
        listenedMs: listened.inMilliseconds,
        deviceId: _deviceId(),
        now: now,
      );
      return true;
    });
  }

  /// Called after the delete of [bounds] worked, still on the chain. A failed
  /// save is logged: the history is deleted either way.
  Future<void> _rememberCleared(ClearBounds bounds) async {
    final at = _wall();
    final end = at + 1;
    final to = bounds.to;
    try {
      await _saveClearedRanges([
        for (final r in _clearedRanges())
          if (at - r.at <= outsideListenMaxAge.inMilliseconds) r,
        (from: bounds.from, to: to == null || to > end ? end : to, at: at),
      ]);
    } on Object catch (e) {
      _log.warning('could not remember a cleared range: ${e.runtimeType}');
    }
  }
}
