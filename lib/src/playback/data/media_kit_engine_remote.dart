part of 'media_kit_engine.dart';

/// Remote-stream half of [MediaKitEngine]: opens that wait for their options
/// outside the command chain, the hand-over of a remote next, and the
/// `on_load` hook entry. State lives in the engine class.
extension _RemoteLoads on MediaKitEngine {
  /// Runs the hook once, for tests that drive it with a scripted console.
  Future<HookOutcome> _runHook() async {
    String? local;
    EngineToken? remote;
    final outcome = await runRemoteLoadHook(
      onAccepted: (path, token) {
        if (token == null) local = path;
        remote = token;
      },
      mpv: _mpv,
      slots: _slots,
      formatOf: _formatOf,
      remoteCache: remoteCache,
      onCode: (token, code) => _codes[token] = code,
      // After dispose the player may be gone: the refusal still goes out, its
      // warnings are noise.
      quiet: _disposed,
    );
    if (!_disposed && outcome != HookOutcome.refused) {
      await _speeds.apply(_mpv, local, remote);
    }
    return outcome;
  }

  /// Registered on media_kit's `on_load`: it is awaited inside the player's
  /// event handler, so it only reads and writes properties.
  Future<void> _onLoad() async {
    try {
      await _runHook();
    } on Object catch (e) {
      _log.warning('load hook failed: ${e.runtimeType}');
    }
  }

  /// A remote current: the old file stops now (quick), the port is asked for
  /// the options outside the chain, and `loadfile` enters the chain only with
  /// them in hand. Returns once the open is registered.
  Future<void> _loadRemote(
    EngineMedia current, {
    EngineMedia? next,
    required bool play,
    required Duration start,
  }) {
    _slots.clear();
    _codes.clear();
    final gen = ++_loadGen;
    final pending = _open.beginCurrent(
      current.token,
      canonicalUrl(current.uri),
      play: play,
      start: start,
      next: next,
    );
    final stopped = _run(_stopForPending);
    unawaited(_openWhenReady(pending, current, stopped, gen));
    return stopped;
  }

  Future<void> _stopForPending() async {
    await _start();
    _wantPlay = false;
    _tracker.reset();
    _heldAppend = null;
    _afterEnd = false;
    _eof = false;
    _rawCurrent = false;
    await _stopMpv();
  }

  Future<void> _openWhenReady(
    PendingOpen pending,
    EngineMedia current,
    Future<void> stopped,
    int gen,
  ) async {
    try {
      await stopped;
      final out = await pending.outcome;
      if (_disposed || !identical(_open.current, pending)) return;
      switch (out.result) {
        case OpenResult.abandoned:
          return;
        case OpenResult.refused:
          _open.release(pending);
          _emit([EngineFailed(current.token, 'stream refused')]);
        case OpenResult.timedOut:
          _open.release(pending);
          _codes[current.token] = codeOptionsTimeout;
          _emit([EngineFailed(current.token, 'stream open timed out')]);
        case OpenResult.options:
          await _run(() => _launchRemote(pending, current, out.options!, gen));
      }
    } on Object catch (e, st) {
      _log.warning('remote open failed: ${e.runtimeType}', e, st);
    }
  }

  Future<void> _launchRemote(
    PendingOpen pending,
    EngineMedia current,
    RemoteOpenOptions options,
    int gen,
  ) {
    // A newer load, stop or dispose may have come in while this waited in the
    // chain: the open is no longer wanted.
    if (_disposed ||
        pending.isAbandoned ||
        !identical(_open.current, pending)) {
      return Future.value();
    }
    _open.release(pending);
    pending.slotted = true;
    final url = pending.url;
    // Once the slot holds the signal, the slot owns it; before that a failed
    // start must complete it so the proxy stops serving this URL.
    var handedToSlots = false;
    return guardLoad(
      current: current,
      emit: (e) => _emit([e]),
      onFailed: () {
        _tracker.reset();
        if (!handedToSlots) pending.abandon();
      },
      body: () async {
        await _start();
        _tracker.reset();
        _afterEnd = false;
        _eof = false;
        _wantPlay = pending.play;
        await set('pause', 'yes');
        // A newer load, stop or dispose came in while this started: its slot
        // must not reach mpv (the check and the slot have no await between).
        if (gen != _loadGen || _disposed) {
          pending.abandon();
          return;
        }
        _slots.replaceWith(
          LoadSlot(
            token: current.token,
            url: url,
            options: options,
            start: pending.start,
            abandoned: pending.abandonedSignal,
          ),
        );
        handedToSlots = true;
        // Raw `loadfile`: `Player.open` would leave the URL (with its token)
        // in a temporary playlist for seconds.
        await command(['loadfile', url, 'replace']);
        final id = await _idOfIndex(0);
        if (id == null) throw StateError('mpv has no entry after open');
        _tracker.startLoad(current.token, id);
        _rawCurrent = true;
        await _setNext(pending.next);
        if (pending.play) await _unpause();
        await _poll();
      },
    );
  }

  /// Appends a remote next once its options are in hand. Not ready (or
  /// refused) means mpv has no next: the controller loads the entry itself at
  /// the end, adopting this resolve.
  Future<void> _handNext(PendingOpen pending, EngineMedia next) async {
    try {
      final out = await pending.outcome;
      if (out.result != OpenResult.options) return;
      Future<void> append() async {
        if (_disposed ||
            pending.isAbandoned ||
            !identical(_open.next, pending) ||
            pending.token != next.token) {
          return;
        }
        final s = await _snapshotAndPromote();
        // Nothing playing: appending would start the next unchecked.
        // The end already came: the controller loads the next itself and may
        // adopt this resolve, so it is not put into mpv.
        if (s.idle || _tracker.currentToken == null) return;
        if (_mustHold(s)) {
          _heldAppend = append;
          return;
        }
        if (s.eofReached && _tracker.currentLoaded) return;
        pending.slotted = true;
        _open.releaseNext(pending);
        _keepOnlyCurrentSlot();
        _slots.addNext(
          LoadSlot(
            token: next.token,
            url: pending.url,
            options: out.options!,
            start: Duration.zero,
            abandoned: pending.abandonedSignal,
          ),
        );
        try {
          await _applyNext(next, s);
        } on Object {
          // The slot was added before the append: a throw before the entry
          // registered must not leave it (and its signal) behind.
          if (_tracker.nextToken != next.token &&
              _tracker.currentToken != next.token) {
            _slots.dropToken(next.token);
          }
          rethrow;
        }
        if (_tracker.nextToken != next.token &&
            _tracker.currentToken != next.token) {
          // Not registered (the append failed): nothing for the hook to pin.
          _slots.dropToken(next.token);
        }
      }

      await _run(append);
    } on Object catch (e, st) {
      _log.warning('remote next hand-over failed: ${e.runtimeType}', e, st);
    }
  }
}
