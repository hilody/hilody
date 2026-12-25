part of 'player_controller.dart';

/// Making the engine match the desired state.
extension _Reconcile on PlayerController {
  Future<void> _reconcileIfDirty() async {
    if (!_dirty || _disposed || _abandoned) return;
    _dirty = false;
    try {
      await _reconcile();
      if (_abandoned) return;
      await _restoreVolume();
      if (_abandoned) return;
      // A fade-out the reconcile did not need (nothing played) is not kept
      // for a later, unrelated pause.
      _fadeOutAsked = false;
    } on Object catch (e, st) {
      _log.warning('reconcile failed: ${e.runtimeType}', null, st);
      // A pause that failed is tried again by the next reconcile, which then
      // restores the volume; until then the engine stays silent.
      if (_restoreVolumePending) _dirty = true;
    } finally {
      _publish();
    }
  }

  /// Empties the engine; the entry stays current.
  ///
  /// [releaseFocus] false keeps the audio focus (a pause that stopped a
  /// load): releasing it would drop the resume after a phone call.
  Future<void> _halt({bool releaseFocus = true}) async {
    if (_abandoned) return;
    await _settleForStop();
    if (_abandoned) return;
    _stopLoadOf = null;
    final engine = _engine;
    _startAt = _position;
    _loaded = null;
    _handedNext = null;
    _loadedOk = false;
    _remoteUri.clear();
    _copyOf.clear();
    if (engine != null) await engine.stop();
    if (_abandoned) return;
    _enginePlaying = false;
    if (!releaseFocus) {
      _focusKept = true;
      return;
    }
    _focusKept = false;
    try {
      await _focus.deactivate();
    } on Object catch (e) {
      _log.fine('deactivate failed: ${e.runtimeType}');
    }
  }

  Future<bool> _activateFocus() async {
    try {
      final granted = await _focus.activate().timeout(_focusTimeout);
      if (granted) _focusKept = false;
      return granted;
    } on Object {
      return false;
    }
  }

  AudioEngine _ensureEngine() {
    final existing = _engine;
    if (existing != null) return existing;
    final engine = _engineFactory();
    _engine = engine;
    // Subscribe in the zone the controller was made in: this runs inside a
    // chain task, and a handler in that zone would call the chain while the
    // task still runs, which the chain asserts against.
    _homeZone.run(() {
      _subs.add(
        engine.events.listen((e) {
          _chain
              .run(() => _onEngineEvent(e))
              .then<void>(
                (_) {},
                onError: (Object err) {
                  _log.warning('engine event failed: $err');
                },
              );
        }),
      );
      _subs.add(
        engine.position.listen((p) {
          // Ticks of a file that is about to be replaced do not count.
          // Only a playing file moves the position: a paused open reports a
          // stray 0.
          if (_disposed ||
              _loaded == null ||
              _atEnd ||
              !_loadedOk ||
              _forceReload ||
              !_enginePlaying ||
              _jumpPending ||
              _cutChecking) {
            return;
          }
          // Second way out should `core-idle` be wrong: a tick past the
          // progress mark, with no seek pending and the engine playing, is
          // sound. A tick at a seek's target proves nothing.
          final seekPending = _seekTarget != null;
          final moved = p > _progressPos;
          if (_staleAfterSeek(p)) return;
          if (_jumpedAhead(p)) return _checkJump();
          _position = p;
          if (p > _furthest) _furthest = p;
          _noteProgress(p);
          if (!seekPending && moved) _setSounding(true);
          _saver.observe(
            entryId: _queue.currentItem?.entryId,
            context: _context,
            position: p,
            playing: true,
          );
          _observeListen();
          _pos.add(_positionView(at: p));
        }),
      );
      _subs.add(engine.sounding.listen(_setSounding));
    });
    unawaited(engine.setVolume(_outVolume).catchError(_volumeFailed));
    // Right after the volume: the engine runs its calls in order, so this
    // lands before the first load.
    unawaited(_sendSpeed());
    return engine;
  }

  /// True for a tick that predates the last seek: the seek is still in
  /// flight, the tick is far from its target and the guard has not run out.
  /// A tick near the target, a new file or the deadline ends the guard.
  bool _staleAfterSeek(Duration tick) {
    final target = _seekTarget;
    if (target == null) return false;
    if (_seekFile != _loaded ||
        _nowMs() > _seekDeadlineMs ||
        (tick - target).abs() <= PlayerController._seekLanded) {
      _seekTarget = null;
      _seekFile = null;
      return false;
    }
    return true;
  }

  Future<void> _reconcile() async {
    if (_abandoned) return;
    _pairedFailureToken = null;
    if (_queue.current == null || _queue.items.isEmpty) {
      await _settleForStop();
      if (_abandoned) return;
      if (_loaded != null || _engine != null) await _halt();
      return;
    }
    if (_intent == PlayIntent.stopped) {
      await _settleForStop();
      if (_abandoned) return;
      if (_loaded != null || _focusKept) await _halt();
      return;
    }

    // Find the entry to play: skip what cannot play, once per run. Entries
    // are resolved in windows of 50, one query each.
    final cache = <int, Playable>{};
    Playable? playable;
    final skippedEntries =
        <
          ({
            int entryId,
            TrackId trackId,
            UnplayableReason reason,
            RemoteOrigin? origin,
          })
        >[];
    var skipped = 0;
    while (true) {
      final item = _queue.currentItem!;
      var resolved = await _playableAt(_queue.current!, cache);
      if (_abandoned) return;
      // Only here: not cached, and the next song is a new load.
      resolved = _unlessPlaying(item.entryId, resolved);
      final bad = _bad.contains(item.entryId);
      if ((resolved is LocalFile || resolved is RemoteStream) && !bad) {
        playable = resolved;
        break;
      }
      if (restoring) {
        // A restored entry that cannot play stays current: no skip, no write.
        return;
      }
      skipped++;
      if (!bad) {
        if (resolved case Unplayable(:final reason, :final origin)) {
          skippedEntries.add((
            entryId: item.entryId,
            trackId: item.trackId,
            reason: reason,
            origin: origin,
          ));
        }
      }
      final i = skipped >= _queue.length
          ? null
          : nextIndex(_queue, auto: false);
      if (i == null || i == _queue.current) {
        _intent = PlayIntent.stopped;
        if (_firstGone == null) _notice(const QueueEnd());
        break;
      }
      _queue = _queue.withCurrent(i, _queue.playNextRunIds);
      _syncRepeatOwner(notify: false);
      _rewind();
      _forceReload = true;
    }
    if (skippedEntries.isNotEmpty) {
      final priorGone = _firstGone;
      final allMissing = skippedEntries.every(
        (e) => e.reason == UnplayableReason.missing,
      );
      if (priorGone != null && allMissing) {
        final sameOrigin =
            priorGone.origin != null &&
            priorGone.sourceName != null &&
            skippedEntries.every((e) => e.origin == priorGone.origin);
        for (final entry in skippedEntries) {
          priorGone.entryIds.add(entry.entryId);
        }
        final total = priorGone.entryIds.length;
        if (sameOrigin) {
          _notice(
            TrackFailed(
              priorGone.title,
              sourceName: priorGone.sourceName,
              cause: RemoteFailureCause.gone,
              code: 'gone',
              count: total,
            ),
          );
        } else {
          // Mixed origins (local missing or another account): keep the first
          // skipped title with neutral wording instead of blaming one account.
          _firstGone = (
            title: priorGone.title,
            origin: null,
            sourceName: null,
            entryIds: priorGone.entryIds,
          );
          _notice(
            TrackSkipped(priorGone.title, UnplayableReason.missing, total),
          );
        }
      } else {
        _firstGone = null;
        final first = skippedEntries.first;
        final title = await _titles.titleOf(first.trackId);
        if (_abandoned) return;
        final count = {for (final e in skippedEntries) e.entryId}.length;
        _notice(TrackSkipped(title, first.reason, count));
      }
    }
    if (playable is! LocalFile && playable is! RemoteStream) {
      if (_loaded != null || _focusKept) await _halt();
      return;
    }

    final current = _queue.currentItem!;
    if (await _stopPausedLoad(playable!, current.entryId) || _abandoned) return;
    final needsLoad =
        _forceReload || _loaded == null || _loaded!.entryId != current.entryId;
    if (needsLoad) {
      // A remote entry is opened only on a play intent and never while its
      // install is paused; an entry that is held keeps its row duration.
      final held = await _holdRemote(playable, current.entryId);
      if (held || _abandoned) return;
    }
    final nextEntry = await _nextCandidate(cache);
    if (_abandoned) return;
    final engine = _ensureEngine();

    if (_forceReload ||
        _loaded == null ||
        _loaded!.entryId != current.entryId) {
      _forceReload = false;
      var play = _intent == PlayIntent.playing;
      if (play) {
        final granted = await _activateFocus();
        if (_abandoned) return;
        if (!granted) {
          _intent = PlayIntent.paused;
          _notice(const FocusDenied());
          // The old song stays at its level until it is stopped or replaced.
          await _settleForStop();
          if (_abandoned) return;
          play = false;
          if (playable is RemoteStream) {
            // A remote entry opens only on a play intent: keep it unopened.
            _forceReload = true;
            _heldDurationMs = playable.durationMs;
            if (_loaded != null) await _halt();
            return;
          }
        }
      }
      // The new load ends only the fade of the old file (the fade-in this
      // same Play armed stays), after the focus answered: until then the old
      // song goes on at its own level.
      if (_playFade != _PlayFade.off && _playFade != _PlayFade.armed) {
        await _settlePlayFade();
        if (_abandoned) return;
      }
      _generation++;
      _handoff++;
      final token = EngineToken(
        entryId: current.entryId,
        generation: _generation,
        handoff: _handoff,
      );
      EngineMedia? nextMedia;
      // A remote next is handed over only while playing (the focus check may
      // just have paused).
      final handNext =
          nextEntry != null && (play || nextEntry.media is! RemoteStream);
      if (handNext) {
        _handoff++;
        nextMedia = _mediaOf(
          EngineToken(
            entryId: nextEntry.entryId,
            generation: _generation,
            handoff: _handoff,
          ),
          nextEntry.media,
          _speedOf(nextEntry.item.trackId),
        );
      }
      _loaded = token;
      _stopLoadOf = null;
      _handedNext = nextMedia?.token;
      _handedTrack = handNext ? nextEntry.item.trackId : null;
      _handedDurationMs = handNext ? _lengthOf(nextEntry.media) : null;
      _handedSkip = handNext ? nextEntry.skip : null;
      _loadedOk = false;
      // The new load replaces whatever sounded: the old file's sound must
      // not pass for this one's.
      _sounding = false;
      _position = _startAt;
      _furthest = _startAt;
      _enginePlaying = play;
      final currentMedia = _mediaOf(token, playable, _activeSpeed);
      _pruneRemote();
      _startStallWatch();
      // A load that starts paused fades nothing in; a playing one starts at
      // level 0 and the ramp follows the first sound.
      if (play && _playFade == _PlayFade.armed) {
        await _enterWaiting(engine);
        if (_abandoned) return;
      } else {
        _disarmPlayFade();
      }
      await engine.load(
        currentMedia,
        next: nextMedia,
        play: play,
        start: _startAt,
      );
      return;
    }

    // Same entry: hand a different next, or flip play/pause. A remote next
    // is handed over only once the focus is granted.
    final wantPlay = _intent == PlayIntent.playing;
    // The engine already plays this entry, or nobody wants it to: there is
    // nothing to fade in.
    if (_enginePlaying || !wantPlay) _disarmPlayFade();
    bool? granted;
    if (wantPlay && !_enginePlaying && nextEntry?.media is RemoteStream) {
      granted = await _activateFocus();
      if (_abandoned) return;
    }
    final handed = granted == false && nextEntry?.media is RemoteStream
        ? null
        : nextEntry;
    if (handed?.entryId != _handedNext?.entryId) {
      _handoff++;
      final media = handed == null
          ? null
          : _mediaOf(
              EngineToken(
                entryId: handed.entryId,
                generation: _generation,
                handoff: _handoff,
              ),
              handed.media,
              _speedOf(handed.item.trackId),
            );
      _handedNext = media?.token;
      _handedTrack = handed?.item.trackId;
      _handedDurationMs = handed == null ? null : _lengthOf(handed.media);
      _handedSkip = handed?.skip;
      _pruneRemote();
      await engine.setNext(media);
      if (_abandoned) return;
    }
    if (wantPlay && !_enginePlaying) {
      final ok = granted ?? await _activateFocus();
      if (_abandoned) return;
      if (ok) {
        _enginePlaying = true;
        _resetProgress();
        _startStallWatch();
        if (_playFade == _PlayFade.armed) {
          await _enterWaiting(engine);
          if (_abandoned) return;
        }
        await engine.play();
      } else {
        _intent = PlayIntent.paused;
        _notice(const FocusDenied());
        await _settlePlayFade();
      }
    } else if (!wantPlay && _enginePlaying) {
      await _pauseEngine(engine);
    }
  }

  static bool _isBlocked(UnplayableReason reason) =>
      reason == UnplayableReason.sourceNotRegistered ||
      reason == UnplayableReason.sourceLocked;

  /// [got] for the entry to play, except that a song already loaded plays on
  /// from its own stream when its source got blocked meanwhile.
  Playable _unlessPlaying(int entryId, Playable got) {
    final token = _loaded;
    if (got is! Unplayable ||
        !_isBlocked(got.reason) ||
        token == null ||
        token.entryId != entryId ||
        !_loadedOk ||
        _forceReload) {
      return got;
    }
    final copy = _copyOf[token];
    if (copy != null) return copy;
    final info = _remoteUri[token];
    if (info == null) return got;
    return RemoteStream(
      info.uri,
      info.durationMs,
      origin: info.origin,
      sourceName: info.sourceName,
    );
  }

  /// The length a source gave for [p], if any.
  int? _lengthOf(Playable? p) => switch (p) {
    LocalFile(:final durationMs) => durationMs,
    RemoteStream(:final durationMs) => durationMs,
    _ => null,
  };

  /// [Playable] of the entry at [index], from [cache] or from one query for
  /// the next 50 entries in play order.
  Future<Playable> _playableAt(int index, Map<int, Playable> cache) async {
    final item = _queue.items[index];
    final hit = cache[item.entryId];
    if (hit != null) return hit;
    final window = _queue.items.sublist(index, min(index + 50, _queue.length));
    final resolved = await _resolver.resolve([
      for (final i in window) i.trackId,
    ]);
    for (final i in window) {
      cache[i.entryId] =
          resolved[i.trackId] ??
          const Unplayable(UnplayableReason.unknownTrack);
    }
    return cache[item.entryId]!;
  }

  /// The entry to hand over as "next": the one after the current (the
  /// current itself under repeat one), or the first playable one after it
  /// (looking at most 50 ahead). Entries passed over are reported in `skip`.
  Future<_NextPick?> _nextCandidate(Map<int, Playable> cache) async {
    // The sleep stop is decided here, with the queue as it is now: nothing is
    // handed over, and the entry is remembered as the one stopped after.
    if (_policy != null && _sleepStopNow(_queue)) {
      _withheldFor = _queue.currentItem?.entryId;
      return null;
    }
    _withheldFor = null;
    var i = nextIndex(_queue, auto: true, loops: _repeatTimes);
    if (i == null) return null;
    final start = _queue.current!;
    var skipped = 0;
    TrackId? first;
    UnplayableReason? reason;
    for (var step = 0; step < 50; step++) {
      final item = _queue.items[i!];
      final bad = _bad.contains(item.entryId);
      final p = bad ? null : await _playableAt(i, cache);
      if (_abandoned) return null;
      if (p is RemoteStream &&
          (_blockFor(p.origin) != null ||
              (_intent != PlayIntent.playing &&
                  item.entryId != _handedNext?.entryId))) {
        // Not opened while paused or paused by a failure: no new hand-over,
        // and the entry is not skipped. A next already handed over stays
        // handed across a pause, so its resolve is not thrown away.
        return null;
      }
      if (p is LocalFile || p is RemoteStream) {
        return _NextPick(
          item,
          p!,
          first == null
              ? null
              : (track: first, reason: reason!, count: skipped),
        );
      }
      if (_queue.repeat == RepeatMode.one) return null;
      skipped++;
      if (!bad && first == null) {
        first = item.trackId;
        if (p case Unplayable(reason: final r)) reason = r;
      }
      final n = i + 1 < _queue.length
          ? i + 1
          : (_queue.repeat == RepeatMode.all ? 0 : null);
      if (n == null || n == start) return null;
      i = n;
    }
    return null;
  }
}

/// The entry handed over as next, and what was passed over to reach it.
class _NextPick {
  const _NextPick(this.item, this.media, this.skip);
  final QueueItem item;
  int get entryId => item.entryId;

  /// A [LocalFile] or a [RemoteStream].
  final Playable media;
  final ({TrackId track, UnplayableReason reason, int count})? skip;
}
