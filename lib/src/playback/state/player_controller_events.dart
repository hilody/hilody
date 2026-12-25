part of 'player_controller.dart';

/// Reacting to the engine. Runs inside the chain, after a token check: events
/// of an older load are dropped.
extension _Events on PlayerController {
  Future<void> _onEngineEvent(EngineEvent e) async {
    if (_abandoned) return;
    _dirty = true;
    switch (e) {
      case EngineLoaded(:final token, :final duration):
        if (token != _loaded) return;
        _duration = duration;
        _storeRemoteDuration(token, duration);
        if (_resolver case final LocalCopyResolver resolver) {
          if (_copyOf[token] case final copy?) {
            resolver.copyOpened(copy);
          } else if (_remoteUri.containsKey(token)) {
            resolver.streamOpened(token.entryId);
          }
        }
        _loadedOk = true;
        _failuresInRow = 0;
        _firstGone = null;
        _trackFails = null;
        _reresolveEntry = null;
        // The restored file opened: the saved session is real.
        _thaw();
        _resetProgress();
        _startStallWatch();
      case EngineAdvanced(:final token):
        if (token.generation != _generation) return;
        await _onAdvanced(token);
      case EngineFailed(:final token, :final code):
        if (token.generation != _generation) return;
        await _onFailed(token, code);
      case EngineEnded(:final token):
        if (token != _loaded) return;
        await _onEnded();
      case EngineSeeked():
        break;
    }
    _publish();
    _flushTrackEnds();
  }

  /// The engine finished the current entry C and moved on to [token]'s
  /// entry. If that is the entry handed over (or, after a replaced hand-over,
  /// the entry that follows C anyway), it becomes current. Otherwise C is
  /// done and the entry after it in the queue as it is now loads at 0: the
  /// finished entry never plays again.
  Future<void> _onAdvanced(EngineToken token) async {
    // A reload is already decided (a jump, a removal of C): it wins before
    // fade state is touched, so an armed fade-in of the new play survives.
    if (_forceReload) return;
    // The engine moved on while a pause was fading out: the fade ends, and
    // the new entry rests at its start like after a sleep stop.
    final pausing = _playFade == _PlayFade.fadingOut;
    // While pausing, the rest below pauses the engine; the level comes back
    // after that, never over a playing engine.
    if (pausing) {
      _endPlayFadeDeferred();
    } else {
      await _settlePlayFade();
      if (_abandoned) return;
    }
    final c = _loaded;
    if (c != null) {
      final f = await _cutOf(c);
      if (_abandoned) return;
      if (f != null) return _actOnCut(c, f, advancedTo: token);
    }
    final follows = nextIndex(_queue, auto: true, loops: _repeatTimes);
    if (_followsQueue(token, follows)) {
      return _promote(token, natural: true, rest: pausing);
    }
    final endedId = _loaded?.entryId;
    final currentBefore = _queue.current;
    final sleep = _sleepStopNow(_queue);
    _generation++;
    _handedNext = null;
    _handedSkip = null;
    var go = follows;
    if (go == null && _endsPass(auto: true)) {
      // C ended a reshuffled pass: the next pass starts with its first entry.
      await _newPass();
      if (_abandoned) return;
      go = 0;
    }
    if (go == null) {
      // C was the last entry and what the engine plays is gone: stop it.
      _loaded = null;
      await _engine?.stop();
      if (_abandoned) return;
      _finishQueue();
      // Stay at the end: a reload of C (paused) must not start at 0.
      _startAt = _position;
      _naturalEnd(endedId, sleep: sleep, queueEnded: true);
      return;
    }
    _naturalEnd(endedId, sleep: sleep, queueEnded: false);
    _jump(
      go,
      user: false,
      loop: !sleep && go == currentBefore && _repeatTimes > 0,
      sleep: sleep,
    );
    if (sleep) _intent = PlayIntent.paused;
  }

  /// Whether the engine's move to [token]'s entry is one the queue accepts:
  /// the handed-over entry, or the one that follows the current anyway.
  bool _followsQueue(EngineToken token, int? follows) {
    final index = _queue.indexOfEntry(token.entryId);
    return index >= 0 && (token == _handedNext || index == follows);
  }

  /// Makes [token]'s entry current after the engine moved to it. [natural]
  /// false (the entry before it was cut short): no sleep stop, no repeat
  /// count, no end bookkeeping.
  Future<void> _promote(
    EngineToken token, {
    required bool natural,
    bool rest = false,
  }) async {
    if (_abandoned) return;
    final index = _queue.indexOfEntry(token.entryId);
    final skip = token == _handedNext ? _handedSkip : null;
    final endedId = _loaded?.entryId;
    // Decided with the queue and count before this move.
    final sleep = natural && _sleepStopNow(_queue);
    final changed = index != _queue.current;
    if (sleep) {
      _dropRepeatTimes();
    } else if (natural && !changed && _repeatTimes > 0) {
      // The same entry again: a loop of a counted repeat uses one play up.
      _repeatTimes--;
      _writeSetting(repeatCountSetting, _repeatTimes);
    }
    _queue = _queue.withCurrent(index, _queue.playNextRunIds);
    _syncRepeatOwner(notify: natural && !sleep && skip == null);
    final handed = token == _handedNext;
    final handedLength = handed ? _handedDurationMs : null;
    _loaded = token;
    _stopLoadOf = null;
    _listenAs = null;
    // A silence that follows the old entry's music keeps its grace.
    _ldSoundedFor = token.entryId;
    _handedNext = null;
    _handedSkip = null;
    _loadedOk = false;
    _duration = null;
    _heldDurationMs = handedLength;
    _handedDurationMs = null;
    _atEnd = false;
    _position = Duration.zero;
    _startAt = Duration.zero;
    _furthest = Duration.zero;
    _resetProgress();
    _pruneRemote();
    _startStallWatch();
    _saveNow();
    // mpv may have missed the file pin or received a speed key for the
    // preceding entry after it advanced. Always repair the playing speed.
    // Send the following speed too. If reconcile skips an unplayable
    // candidate, setNext carries the speed of its replacement.
    final following = nextIndex(_queue, auto: true, loops: _repeatTimes);
    await _sendSpeed(
      following: following == null ? null : _queue.items[following].trackId,
    );
    if (_abandoned) return;
    if (natural) {
      // The sleep bookkeeping comes first: the title lookup below reads the
      // database and must not be able to lose the stop.
      _naturalEnd(endedId, sleep: sleep, queueEnded: false);
      // The engine already started the next entry: rest at its start.
      if (sleep || rest) {
        await _restAtStart();
        if (_abandoned) return;
      }
    }
    if (skip != null) {
      final title = await _titles.titleOf(skip.track);
      if (_abandoned) return;
      _notice(TrackSkipped(title, skip.reason, skip.count));
    }
    if (!handed) await _publishRowLength(token);
  }

  /// An entry the engine moved to without a hand-over has no length yet:
  /// publish the one its source gave until the file reports its own. Dropped
  /// when the entry is no longer the loaded one.
  Future<void> _publishRowLength(EngineToken token) async {
    final int? length;
    try {
      length = _lengthOf(
        await _playableAt(_queue.indexOfEntry(token.entryId), {}),
      );
    } on Object catch (e) {
      // Cosmetic: the file's own length arrives with its load event.
      _log.fine('row length not resolved: ${e.runtimeType}');
      return;
    }
    if (_abandoned ||
        _disposed ||
        _loaded != token ||
        _loadedOk ||
        _heldDurationMs != null) {
      return;
    }
    _heldDurationMs = length;
    _pos.add(_positionView());
  }

  Future<void> _onFailed(EngineToken token, String? code) async {
    // A reload is already decided (a jump, a removal of C): it wins before
    // fade state is touched. Only the handed next that an automatic failure
    // skip just selected may still report its paired failure from this load.
    final paired =
        _pairedFailureToken != null &&
        token == _pairedFailureToken &&
        token == _handedNext &&
        token.entryId == _queue.currentItem?.entryId;
    if (_forceReload && !paired) return;
    _pairedFailureToken = null;
    await _settlePlayFade();
    if (_abandoned) return;
    final copy = _copyOf.remove(token);
    if (copy != null) return _onCopyFailed(token, copy);
    if (restoring && (token == _loaded || token == _handedNext)) {
      // The restored file did not open (drive gone, file moved) although the
      // library lists it. It stays current; nothing is said, skipped or
      // saved. Bumping the generation drops the rest of this load's events
      // (the handed next failing or loading). A user Play retries once, then
      // skips with a notice.
      final current = _queue.currentItem;
      if (current != null) _bad.add(current.entryId);
      _generation++;
      _loaded = null;
      _handedNext = null;
      _handedSkip = null;
      _loadedOk = false;
      _enginePlaying = false;
      await _engine?.stop();
      return;
    }
    final current = _loaded;
    if (current != null && token == _handedNext) {
      // mpv went idle: the opened current may have been cut short.
      final f = await _cutOf(current);
      if (_abandoned) return;
      if (f != null) return _actOnCut(current, f);
    }
    final remote = _remoteUri[token];
    if (remote != null) return _onRemoteFailed(token, remote, code);
    final failure = await _fileFailureOf(token);
    if (_abandoned) return;
    await _skipFailed(
      token,
      notice: (title) => failure.kind == PlayFailureKind.fileMissing
          ? TrackSkipped(title, UnplayableReason.missing, 1)
          : TrackFailed(title),
    );
  }

  /// A local copy did not open: its entry plays from the stream instead. No
  /// notice, no bad mark; a stream that fails too takes the usual path.
  Future<void> _onCopyFailed(EngineToken token, LocalCopy copy) async {
    // First: every resolve from here on answers with the stream.
    if (_resolver case final LocalCopyResolver resolver) {
      unawaited(resolver.refuse(copy, token.entryId));
    }
    final current = _loaded;
    if (current != null && token == _handedNext) {
      // mpv went idle: the opened current may have been cut short.
      final f = await _cutOf(current);
      if (_abandoned) return;
      if (f != null) return _actOnCut(current, f);
    }
    if (token != _loaded && token != _handedNext) return;
    // Drops the rest of this load's events.
    _generation++;
    if (token == _handedNext) {
      if (_loadedOk && !_forceReload) {
        // The current one played to its end; only the hand-over failed.
        _handedNext = null;
        _handedSkip = null;
        return _onEnded();
      }
      _makeHandedNextCurrent(token);
    } else if (_loadedOk) {
      _startAt = _position;
    }
    _forceReload = true;
  }

  /// Records and emits a track-level failure notice, grouping consecutive
  /// gone failures under the first skipped title (or neutral wording when
  /// origins mix).
  void _emitTrackFailureNotice(
    int entryId,
    PlaybackNotice built, {
    RemoteOrigin? origin,
  }) {
    final PlaybackNotice emitted;
    if (built is TrackFailed &&
        built.cause == RemoteFailureCause.gone &&
        built.sourceName != null &&
        origin != null) {
      final prev = _firstGone;
      if (prev == null) {
        _firstGone = (
          title: built.title,
          origin: origin,
          sourceName: built.sourceName,
          entryIds: {entryId},
        );
        emitted = built;
      } else {
        prev.entryIds.add(entryId);
        if (prev.origin == origin && prev.sourceName != null) {
          emitted = TrackFailed(
            prev.title,
            sourceName: prev.sourceName,
            cause: built.cause,
            code: built.code,
            count: prev.entryIds.length,
            retry: built.retry,
          );
        } else {
          // Mixed origins keep the first skipped title with neutral wording.
          _firstGone = (
            title: prev.title,
            origin: null,
            sourceName: null,
            entryIds: prev.entryIds,
          );
          emitted = TrackSkipped(
            prev.title,
            UnplayableReason.missing,
            prev.entryIds.length,
          );
        }
      }
    } else {
      _firstGone = null;
      emitted = built;
    }
    _notice(emitted);
  }

  /// The track-level failure path: one [TrackFailed] notice, the entry is
  /// marked bad and the queue moves on (the same for files and remote tracks).
  Future<void> _skipFailed(
    EngineToken token, {
    RemoteOrigin? origin,
    required PlaybackNotice Function(String title) notice,
  }) async {
    final item = _queue.items.where((i) => i.entryId == token.entryId);
    final title = item.isEmpty ? '' : await _titles.titleOf(item.first.trackId);
    if (_abandoned) return;
    _emitTrackFailureNotice(token.entryId, notice(title), origin: origin);
    _failuresInRow++;
    _bad.add(token.entryId);
    if (_failuresInRow >= _queue.length) {
      _intent = PlayIntent.stopped;
      return;
    }
    if (token == _handedNext) {
      // mpv left the current and could not open the next: it is empty. Make
      // the failed entry current; the reconcile skips it and loads the one
      // after it.
      _makeHandedNextCurrent(token);
      return;
    }
    if (token == _loaded) {
      final i = await _stepIndex(auto: false);
      if (_abandoned) return;
      if (i == null) {
        _intent = PlayIntent.stopped;
        return;
      }
      _jump(i, user: false, notifyRepeatDrop: false);
      final next = _handedNext;
      if (next != null && next.entryId == _queue.currentItem?.entryId) {
        _pairedFailureToken = next;
      }
    }
  }

  Future<void> _onEnded() async {
    // A reload is already decided (a cut handled, a jump) or the queue
    // already ended: a late end of the old file must not count or cancel a
    // newly armed fade-in.
    if (_forceReload || _atEnd) return;
    await _settlePlayFade();
    if (_abandoned) return;
    final c = _loaded;
    if (c != null) {
      final f = await _cutOf(c);
      if (_abandoned) return;
      if (f != null) return _actOnCut(c, f);
    }
    final endedId = _loaded?.entryId;
    final currentBefore = _queue.current;
    final sleep = _sleepEndsNow(endedId);
    final i = await _stepIndex(auto: true);
    if (_abandoned) return;
    _naturalEnd(endedId, sleep: sleep, queueEnded: i == null);
    if (i == null) {
      // Paused at the end: a song added later waits, paused. The engine is
      // told, so a late hand-over does not start playing by itself.
      try {
        await _engine?.pause();
      } on Object catch (e, st) {
        if (_abandoned) return;
        _log.warning('pause at queue end failed: ${e.runtimeType}', null, st);
      }
      if (_abandoned) return;
      _finishQueue();
      return;
    }
    _jump(
      i,
      user: false,
      loop: !sleep && i == currentBefore && _repeatTimes > 0,
      sleep: sleep,
    );
    // A sleep stop: the next entry loads paused at its start.
    if (sleep) _intent = PlayIntent.paused;
  }

  void _finishQueue() {
    _intent = PlayIntent.paused;
    _enginePlaying = false;
    _atEnd = true;
    _position = _duration ?? _position;
    _saveNow();
    _notice(const QueueEnd());
  }
}

/// A remote row its source gave no length for gets the length the engine
/// measured, from the stream or from its local copy, once.
extension _RemoteDuration on PlayerController {
  /// Fire and forget: a failed write is logged and never reaches playback.
  /// The track id is read now, so a quick switch of entries cannot send the
  /// length to another row; the store itself only fills an empty remote row.
  void _storeRemoteDuration(EngineToken token, Duration duration) {
    if (_disposed) return;
    final info = _remoteUri[token];
    final copy = _copyOf[token];
    final known = info?.durationMs ?? copy?.durationMs;
    if ((info == null && copy == null) || (known != null && known > 0)) return;
    final ms = duration.inMilliseconds;
    if (ms <= 0) return;
    final index = _queue.indexOfEntry(token.entryId);
    if (index < 0) return;
    final id = _queue.items[index].trackId;
    if (!_durationOffered.add(id)) return;
    unawaited(
      _durations.storeIfMissing(id, ms).catchError((Object e, StackTrace st) {
        _durationOffered.remove(id);
        _log.warning('storing the duration of $id failed: $e', e, st);
      }),
    );
  }
}
