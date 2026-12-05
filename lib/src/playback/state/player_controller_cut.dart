part of 'player_controller.dart';

/// Shortest part of a remote entry that may be missing at its end and still
/// count as a natural end (the greater of this and 1 % of the duration).
const _endMargin = Duration(seconds: 5);

/// Consecutive track-class cuts of one install after which playback pauses
/// instead of skipping again.
const _cutsBeforePause = 3;

/// A remote entry that ended before its end: the stream was cut. Runs inside
/// the chain. A cut is not a natural end: no end event, no sleep stop use.
extension _Cut on PlayerController {
  /// The record of a cut of [c], or null when [c] ended for real: not an
  /// opened remote entry, no record, or played to within the margin of its
  /// end. The port is asked for at most [_failureTimeout]. [askNearEnd]: ask
  /// even when near the end (the stall check decides what that means).
  Future<RemoteFailure?> _cutOf(
    EngineToken c, {
    bool askNearEnd = false,
  }) async {
    final info = _remoteUri[c];
    if (info == null || c != _loaded || !_loadedOk || _forceReload) {
      return null;
    }
    if (!askNearEnd && _nearEnd(info)) return null;
    _cutChecking = true;
    final RemoteFailure? f;
    try {
      f = await _failureWithin(info.uri);
    } finally {
      _cutChecking = false;
    }
    // The world may have moved while the port was asked.
    if (_disposed || c != _loaded || c.generation != _generation) return null;
    return f;
  }

  /// True when the furthest position reached is within the margin of the
  /// entry's end. An unknown duration is never near the end.
  bool _nearEnd(_RemoteInfo info) {
    final known =
        _duration ??
        (info.durationMs == null
            ? null
            : Duration(milliseconds: info.durationMs!));
    if (known == null || known <= Duration.zero) return false;
    final onePercent = known ~/ 100;
    final margin = onePercent > _endMargin ? onePercent : _endMargin;
    return _furthest >= known - margin;
  }

  /// Handles the cut [f] of the opened remote entry [c]. [advancedTo] is the
  /// token mpv already moved on to, when the cut shows as an advance.
  Future<void> _actOnCut(
    EngineToken c,
    RemoteFailure f, {
    EngineToken? advancedTo,
  }) async {
    final info = _remoteUri[c];
    if (info == null) return;
    // The resume point: ticks of the next file or a stalled buffer are not.
    _position = _furthest;
    _startAt = _furthest;
    if (f.failureClass != RemoteFailureClass.track) {
      await _pauseAt(c, f);
      _saveNow();
      return;
    }
    final kind = f.kind;
    if (kind == RemoteFailureKind.sourceRemoved ||
        kind == RemoteFailureKind.proLocked) {
      return _actOnRemoteFailure(c, info, f, null);
    }
    final count = _cutsInRow?.installId == info.installId
        ? _cutsInRow!.count + 1
        : 1;
    _cutsInRow = (installId: info.installId, count: count);
    if (count >= _cutsBeforePause) {
      _cutsInRow = null;
      await _pauseAt(
        c,
        RemoteFailure(
          RemoteFailureKind.busy,
          installId: info.installId,
          sourceName: info.sourceName,
        ),
      );
      _saveNow();
      return;
    }
    TrackFailed notice(String title) => TrackFailed(
      title,
      sourceName: f.sourceName,
      cause: f.cause ?? RemoteFailureCause.other,
      code: f.code,
    );
    final next = advancedTo;
    if (next != null &&
        next.entryId != c.entryId &&
        _followsQueue(
          next,
          nextIndex(_queue, auto: true, loops: _repeatTimes),
        )) {
      // mpv already plays the entry after C: keep it, C is failed and done.
      final title = await _titleOfEntry(c.entryId);
      await _promote(next, natural: false);
      _bad.add(c.entryId);
      _notice(notice(title));
      return;
    }
    _generation++;
    _handedNext = null;
    _handedSkip = null;
    await _skipFailed(c, notice: notice);
  }

  Future<String> _titleOfEntry(int entryId) async {
    final item = _queue.items.where((i) => i.entryId == entryId);
    return item.isEmpty ? '' : _titles.titleOf(item.first.trackId);
  }
}
