part of 'player_controller.dart';

/// Shortest part of a remote entry that may be missing at its end and still
/// count as a natural end (the greater of this and 1 % of the duration).
const _endMargin = Duration(seconds: 5);

/// Consecutive track-class cuts of one install after which playback pauses
/// instead of skipping again.
const _cutsBeforePause = 3;

/// Real play past a seek's target that shows the seek landed.
const _heardAfterSeek = Duration(seconds: 2);

/// A remote entry that ended before its end: the stream was cut. Runs inside
/// the chain. A cut is not a natural end: no end event, no sleep stop use.
extension _Cut on PlayerController {
  /// True for a tick of a remote entry far past the target of the user's last
  /// seek, before any real play there: mpv could not open the target (the
  /// proxy cut the request) and plays on where it had read. Ticks at the
  /// target, just past it or behind it prove nothing and keep the check
  /// armed; real play past it or a new file ends it.
  bool _jumpedAhead(Duration p) {
    final target = _unheardSeek;
    if (target == null) return false;
    if (_unheardFile != _loaded) {
      _unheardSeek = null;
      return false;
    }
    final ahead = p - target;
    if (ahead > _endMargin) return true;
    if (ahead >= _heardAfterSeek) _unheardSeek = null;
    return false;
  }

  /// Asks the port whether the stream was cut. A record goes through the cut
  /// rule with the position set back to the seek's target: a network or source
  /// failure pauses there with its notice (offline, busy, rate limit), a track
  /// failure skips the entry as everywhere else. None (or an answer too late):
  /// the position is real and the next tick counts from there. Ticks are held
  /// back while the port is asked; the check is spent either way.
  void _checkJump() {
    final token = _loaded!;
    final target = _unheardSeek!;
    final serial = _seekSerial;
    _unheardSeek = null;
    _jumpPending = true;
    // Another file, a reload or a dispose is caught by [_cutOf] itself.
    bool stale() => serial != _seekSerial;
    _chain
        .run(() async {
          if (stale()) return;
          final f = await _cutOf(token);
          if (f == null || stale()) return;
          // The target, not the place mpv jumped to.
          _position = target;
          _furthest = target;
          _startAt = target;
          _resetProgress();
          _dirty = true;
          await _actOnCut(token, f);
          _publish();
          _flushTrackEnds();
        })
        .then<void>(
          (_) {},
          onError: (Object e) {
            if (_disposed) {
              _log.fine('jump check dropped: $e');
            } else {
              _log.warning('jump check failed: $e');
            }
          },
        )
        .whenComplete(() => _jumpPending = false);
  }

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

  /// The engine says [c] is over, resting or already on [advancedTo]. True
  /// when it did not really end and that is handled here: a recorded cut, or a
  /// bad stored copy. mpv reports a file with a rubbish body as a plain end,
  /// so an end before half of the length asks for the copy too; later than
  /// that the length itself may be wrong.
  Future<bool> _endedEarly(EngineToken c, {EngineToken? advancedTo}) async {
    final f = await _cutOf(c);
    if (_abandoned) return true;
    if (f != null) {
      await _actOnCut(c, f, advancedTo: advancedTo);
      return true;
    }
    final info = _remoteUri[c];
    // The same guards as [_cutOf], whose null also means "too late to ask".
    if (info == null ||
        c != _loaded ||
        c.generation != _generation ||
        !_loadedOk ||
        _forceReload) {
      return false;
    }
    final known = _knownLength(info);
    if (known == null || _furthest * 2 >= known || !_dropCached(info.uri)) {
      return false;
    }
    _position = _furthest;
    await _reloadFailed(c);
    return true;
  }

  /// The engine's length of the entry, else the row's (the engine reports
  /// zero when it does not know it). Null when neither is known.
  Duration? _knownLength(_RemoteInfo info) {
    final engineLength = _duration;
    if (engineLength != null && engineLength > Duration.zero) {
      return engineLength;
    }
    final ms = info.durationMs;
    return ms == null || ms <= 0 ? null : Duration(milliseconds: ms);
  }

  /// True when the furthest position reached is within the margin of the
  /// entry's end. An unknown duration is never near the end.
  bool _nearEnd(_RemoteInfo info) {
    final known = _knownLength(info);
    if (known == null) return false;
    final onePercent = known ~/ 100;
    final margin = onePercent > _endMargin ? onePercent : _endMargin;
    return _furthest >= known - margin;
  }

  /// [RemotePlayback.dropCached]; a port that misbehaves keeps the usual
  /// path.
  bool _dropCached(Uri uri) {
    try {
      return _remote.dropCached(uri);
    } on Object catch (e) {
      _log.warning('drop-cached question failed: $e');
      return false;
    }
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
    // A bad stored copy says nothing about the song or its source.
    if (_dropCached(info.uri)) return _reloadFailed(c);
    // A handshake refused mid-song is the network changing (a sign-in page),
    // not this song: it just played from there.
    if (f.failureClass != RemoteFailureClass.track ||
        f.cause == RemoteFailureCause.insecure) {
      await _pauseAt(c, f);
      if (_abandoned) return;
      _saveNow();
      return;
    }
    final kind = f.kind;
    if (kind == RemoteFailureKind.sourceRemoved ||
        kind == RemoteFailureKind.proLocked) {
      return _actOnRemoteFailure(c, info, f, null);
    }
    final count = _cutsInRow?.origin == info.origin ? _cutsInRow!.count + 1 : 1;
    _cutsInRow = (origin: info.origin, count: count);
    if (count >= _cutsBeforePause) {
      _cutsInRow = null;
      await _pauseAt(
        c,
        RemoteFailure(
          RemoteFailureKind.busy,
          origin: info.origin,
          sourceName: info.sourceName,
        ),
      );
      if (_abandoned) return;
      _saveNow();
      return;
    }
    final failure = _remoteFailure(f.cause, f.sourceName, f.code);
    final next = advancedTo;
    if (next != null &&
        next.entryId != c.entryId &&
        _followsQueue(
          next,
          nextIndex(_queue, auto: true, loops: _repeatTimes),
        )) {
      // mpv already plays the entry after C: keep it, C is failed and done.
      // Ticks of the next file are held back while C's title is read: they
      // are not C's. C's failure is told before the entries passed over.
      _bad.add(c.entryId);
      if (_trackOfEntry(c.entryId) case final id?) _mark(id, failure);
      _cutChecking = true;
      try {
        await _noteSkipped([_failedSkip(c.entryId, failure, info.origin)]);
      } finally {
        _cutChecking = false;
      }
      if (_abandoned) return;
      await _promote(next, natural: false);
      return;
    }
    _generation++;
    _handedNext = null;
    _handedSkip = null;
    await _failAt(c, failure, origin: info.origin);
  }
}
