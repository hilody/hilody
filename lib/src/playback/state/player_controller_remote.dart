part of 'player_controller.dart';

/// What the controller keeps about a remote token it handed to the engine.
typedef _RemoteInfo = ({
  Uri uri,
  RemoteOrigin origin,
  String sourceName,
  String? songId,
  int? durationMs,
});

/// Longest wait for the port's answer after a remote entry failed.
const _failureTimeout = Duration(seconds: 2);

/// A source- or network-level failure that holds remote entries back: one
/// install ([PlayerController._blocks]) or every remote entry
/// ([PlayerController._offline]). The controller owns the end of a rate limit
/// on the wall clock; no widget decides it.
class _Block {
  _Block({
    required this.failure,
    required this.episode,
    required this.untilMs,
    required this.lengthMs,
    required int nowMs,
  }) : _seenMs = nowMs;

  final RemoteFailure failure;
  final int episode;

  /// Wall-clock end (ms); null = lifted only by a user command.
  int? untilMs;

  /// The pause as first announced; the remaining time never exceeds it.
  final int lengthMs;
  int _seenMs;

  /// Time left at [nowMs]. A clock that went back moves the end back by the
  /// same amount, so the pause is never longer than announced.
  int remainingMs(int nowMs) {
    final until = untilMs;
    if (until == null) return 0;
    if (nowMs < _seenMs) untilMs = until - (_seenMs - nowMs);
    _seenMs = nowMs;
    final left = untilMs! - nowMs;
    return left > lengthMs ? lengthMs : left;
  }
}

/// Remote entries: when they may open, what a failure of one does.
extension _Remote on PlayerController {
  /// Row duration of a remote current that is not opened.
  Duration? get _heldDuration =>
      _heldDurationMs == null ? null : Duration(milliseconds: _heldDurationMs!);

  /// The block that applies to a remote entry of [origin] now. An expired
  /// rate limit is dropped here; offline covers every install.
  _Block? _blockFor(RemoteOrigin origin) {
    final offline = _offline;
    if (offline != null) return offline;
    final block = _blocks[origin];
    if (block == null) return null;
    if (block.untilMs != null && block.remainingMs(_nowMs()) <= 0) {
      _blocks.remove(origin);
      return null;
    }
    return block;
  }

  /// The block that holds [stream] back. A song stored whole needs neither the
  /// network nor a server that answers; an account or a setting it still does.
  _Block? _holding(RemoteStream stream) {
    if (!stream.cached) return _blockFor(stream.origin);
    final own = _blocks[stream.origin];
    return switch (own?.failure.kind) {
      RemoteFailureKind.authRequired || RemoteFailureKind.needsConfig => own,
      _ => null,
    };
  }

  /// A user command moves or starts playback: pauses that wait for the user
  /// end. A rate limit ends only by the clock.
  void _liftUserBlocks() {
    _offline = null;
    _lostEntries.clear();
    _blocks.removeWhere((_, b) => b.untilMs == null);
  }

  /// What the engine is given for [p] (a local file or a remote stream).
  EngineMedia _mediaOf(EngineToken token, Playable p, double speed) {
    if (p is RemoteStream) {
      _remoteUri[token] = (
        uri: p.uri,
        origin: p.origin,
        sourceName: p.sourceName,
        songId: p.songId,
        durationMs: p.durationMs,
      );
      return EngineMedia.remote(token, p.uri.toString(), speed: speed);
    }
    if (p is LocalCopy) _copyOf[token] = p;
    _localPath[token] = (p as LocalFile).path;
    return EngineMedia(
      token,
      p.path,
      speed: speed,
      format: p is LocalCopy ? p.format : null,
    );
  }

  /// Forgets remote and copy tokens the engine no longer has.
  void _pruneRemote() {
    _remoteUri.removeWhere((t, _) => t != _loaded && t != _handedNext);
    _copyOf.removeWhere((t, _) => t != _loaded && t != _handedNext);
    _localPath.removeWhere((t, _) => t != _loaded && t != _handedNext);
  }

  /// mpv could not open the handed-over next [token]: forget the hand-off and
  /// make its entry current (the reconcile then skips or re-resolves it).
  void _makeHandedNextCurrent(EngineToken token) {
    final index = _queue.indexOfEntry(token.entryId);
    _handedNext = null;
    _handedSkip = null;
    _loaded = null;
    // Both tokens are null now: this drops every stream URI, as _halt does.
    _pruneRemote();
    if (index >= 0) _jump(index, user: false, notifyRepeatDrop: false);
  }

  /// A remote current is opened only when the user wants playback and its
  /// install is not paused. True = the reconcile stops here (nothing opens).
  Future<bool> _holdRemote(Playable? playable, int entryId) async {
    // Until the file opens the published length is the source's own.
    if (playable is! RemoteStream) {
      _heldDurationMs = _lengthOf(playable);
      return false;
    }
    final block = _holding(playable);
    if (block != null) {
      _heldDurationMs = playable.durationMs;
      await _settleForStop();
      if (_abandoned) return true;
      await _holdBlocked(block, playable.songId);
      return true;
    }
    if (_intent != PlayIntent.playing) {
      _heldDurationMs = playable.durationMs;
      await _settleForStop();
      if (_abandoned) return true;
      if (_loaded != null) await _halt();
      return true;
    }
    _heldDurationMs = playable.durationMs;
    return false;
  }

  /// The reconcile reached an entry whose install is paused: it stays
  /// current, nothing is loaded, intent becomes paused. The notice shows when
  /// that takes the intent from playing, or for a new (block, entry) pair; a
  /// paused drain on the same entry says nothing.
  Future<void> _holdBlocked(_Block b, String? songId) async {
    final wasPlaying = _intent == PlayIntent.playing;
    _intent = PlayIntent.paused;
    if (_loaded != null) await _halt();
    if (_abandoned) return;
    _markBlocked(_queue.currentItem!.entryId, b.failure);
    final key = (b.episode, _queue.currentItem!.entryId);
    if (wasPlaying || key != _lastBlockNotice) {
      _lastBlockNotice = key;
      _notice(_pausedNotice(b, songId));
    }
  }

  /// The failure of a remote entry, classified (order: the port's record
  /// within [_failureTimeout], then the engine's code).
  Future<void> _onRemoteFailed(
    EngineToken token,
    _RemoteInfo info,
    String? code,
  ) async {
    var f = await _failureWithin(info.uri);
    if (_abandoned) return;
    if (f == null && code == 'options-timeout') {
      f = RemoteFailure(
        RemoteFailureKind.busy,
        origin: info.origin,
        sourceName: info.sourceName,
      );
    }
    return _actOnRemoteFailure(token, info, f, code);
  }

  /// What a classified failure [f] of [token]'s entry does: a pause for a
  /// source or network failure, a re-resolve for a removed / locked plugin,
  /// otherwise a skip. [code] is the engine's code when the port had none.
  Future<void> _actOnRemoteFailure(
    EngineToken token,
    _RemoteInfo info,
    RemoteFailure? f,
    String? code,
  ) async {
    if (f != null && f.failureClass != RemoteFailureClass.track) {
      return _pauseAt(token, f);
    }
    final kind = f?.kind;
    if ((kind == RemoteFailureKind.sourceRemoved ||
            kind == RemoteFailureKind.proLocked) &&
        _reresolveEntry != token.entryId) {
      // Ask the resolver once more: the skip loop groups the entry into one
      // "skipped, plugin removed" notice. Not a failure of the track.
      _reresolveEntry = token.entryId;
      // Drops the rest of this load's events (a handed next failing too).
      _generation++;
      if (token == _handedNext) _makeHandedNextCurrent(token);
      _forceReload = true;
      return;
    }
    await _failAt(
      token,
      _remoteFailure(
        f?.cause,
        f?.sourceName ?? info.sourceName,
        f?.code ?? code,
      ),
      origin: f?.origin ?? info.origin,
    );
  }

  /// The port's record of [uri], or null after [_failureTimeout] or an
  /// error. Bounded by a cancellable timer so the chain never freezes.
  Future<RemoteFailure?> _failureWithin(Uri uri) {
    final done = Completer<RemoteFailure?>();
    void finish(RemoteFailure? f) {
      if (!done.isCompleted) done.complete(f);
    }

    final timer = _oneShot(_failureTimeout, () {
      _log.warning('failureOf timed out');
      finish(null);
    });
    try {
      _remote
          .failureOf(uri)
          .then<void>(
            finish,
            onError: (Object e) {
              _log.warning('failureOf failed: ${e.runtimeType}');
              finish(null);
            },
          );
    } on Object catch (e) {
      _log.warning('failureOf failed: ${e.runtimeType}');
      finish(null);
    }
    return done.future.whenComplete(timer.cancel);
  }

  /// Source- or network-level failure of [token]'s entry: playback pauses at
  /// that entry, nothing is skipped or marked bad, one notice.
  Future<void> _pauseAt(EngineToken token, RemoteFailure f) async {
    // Read before the halt forgets the token.
    final songId = _remoteUri[token]?.songId;
    // Drops the rest of this load's events: a failed + advanced pair of one
    // snapshot must not make the next entry current.
    _generation++;
    _forceReload = true;
    // Retry after a failure starts a listen of its own.
    _listenAs = null;
    final index = _queue.indexOfEntry(token.entryId);
    if (index >= 0 && index != _queue.current) {
      _jump(index, user: false, notifyRepeatDrop: false);
    }
    if (f.kind == RemoteFailureKind.offline && await _skipToLocal()) return;
    _intent = PlayIntent.paused;
    await _halt();
    if (_abandoned) return;
    _markBlocked(token.entryId, f);
    final now = _nowMs();
    final episode = ++_blockEpisode;
    final _Block block;
    switch (f.kind) {
      case RemoteFailureKind.offline:
        block = _offline = _Block(
          failure: f,
          episode: episode,
          untilMs: null,
          lengthMs: 0,
          nowMs: now,
        );
      case RemoteFailureKind.rateLimited:
        // A missing end is a port bug: pause a minute, recoverable.
        // A past end is a pause that is already over; a pause never exceeds
        // the length the port announced.
        var length = (f.until?.millisecondsSinceEpoch ?? now + 60000) - now;
        final announced = f.pauseLength?.inMilliseconds;
        if (announced != null && length > announced) length = announced;
        if (length < 0) length = 0;
        block = _blocks[f.origin] = _Block(
          failure: f,
          episode: episode,
          untilMs: now + length,
          lengthMs: length,
          nowMs: now,
        );
      default:
        block = _blocks[f.origin] = _Block(
          failure: f,
          episode: episode,
          untilMs: null,
          lengthMs: 0,
          nowMs: now,
        );
    }
    _lastBlockNotice = (episode, token.entryId);
    _notice(_pausedNotice(block, songId));
  }

  /// The network gave up on the current entry: playback goes on at the next
  /// one that plays from this device. False = the pause stays (no such entry,
  /// or the user chose this one). A later entry that needs the network is
  /// tried again, so a network that came back is used.
  Future<bool> _skipToLocal() async {
    final current = _queue.currentItem!;
    if (_intent != PlayIntent.playing ||
        current.entryId == _askedEntry ||
        _queue.repeat == RepeatMode.one ||
        _repeatTimes > 0) {
      return false;
    }
    // Two stored songs that fail all the same must not hand over to each other
    // for ever.
    _lostEntries.add(current.entryId);
    final wraps =
        _queue.repeat == RepeatMode.all ||
        _queue.repeat == RepeatMode.allShuffled;
    _Skip offline(QueueItem item) => _unplayableSkip(
      item.entryId,
      item.trackId,
      UnplayableReason.offline,
      null,
    );
    final passed = [offline(current)];
    final cache = <int, Playable>{};
    var i = _queue.current!;
    // shortcut: looks 500 entries ahead, so the transport commands are not
    // held up by a huge queue of streams; a file further on is not found.
    final ahead = min(_queue.length, 500);
    for (var step = 1; step < ahead; step++) {
      // A sleep stop due after the entry before holds here.
      if (_policy != null &&
          _sleepStopNow(_queue.withCurrent(i, _queue.playNextRunIds))) {
        return false;
      }
      if (++i == _queue.length) {
        if (!wraps) return false;
        i = 0;
      }
      final item = _queue.items[i];
      if (_bad.contains(item.entryId)) continue;
      final p = await _playableAt(i, cache);
      if (_abandoned) return true;
      if (p is LocalFile ||
          p is RemoteStream &&
              p.cached &&
              _holding(p) == null &&
              !_lostEntries.contains(item.entryId)) {
        await _noteSkipped(passed);
        if (!_abandoned) _jump(i, user: false, notifyRepeatDrop: false);
        return true;
      }
      passed.add(
        p is Unplayable
            ? _unplayableSkip(item.entryId, item.trackId, p.reason, p.origin)
            : offline(item),
      );
    }
    return false;
  }

  PlaybackPaused _pausedNotice(_Block b, String? songId) {
    final f = b.failure;
    final entryId = _queue.currentItem?.entryId;
    final next = entryId == null ? null : _nextAfter(entryId);
    return switch (f.kind) {
      RemoteFailureKind.offline => PausedOffline(retry: _retry, next: next),
      RemoteFailureKind.rateLimited => PausedRateLimited(
        sourceName: f.sourceName,
        pauseLength: f.pauseLength ?? Duration(milliseconds: b.lengthMs),
        remaining: Duration(milliseconds: max(0, b.remainingMs(_nowMs()))),
        retry: _retry,
      ),
      RemoteFailureKind.needsConfig || RemoteFailureKind.authRequired =>
        PausedNeedsConfig(sourceName: f.sourceName, origin: f.origin),
      _ => PausedSourceBusy(
        sourceName: f.sourceName,
        retry: _retry,
        next: next,
        installId: switch (f.origin) {
          PluginOrigin(:final installId) => installId,
          CloudOrigin() => null,
        },
        songId: songId,
      ),
    };
  }

  /// The notice's retry: a user play on the chain. Safe after dispose.
  void _retry() {
    if (_disposed) return;
    unawaited(
      play().then<void>(
        (_) {},
        onError: (Object e) {
          _log.fine('retry did not run: ${e.runtimeType}');
        },
      ),
    );
  }
}
