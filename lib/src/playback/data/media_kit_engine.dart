import 'dart:async';

import 'package:clock/clock.dart';
import 'package:logging/logging.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:media_kit/media_kit.dart';

import '../domain/audio_engine.dart';
import '../domain/equalizer.dart';
import '../domain/playback_speed.dart';
import '../domain/remote_playback.dart';
import '../domain/replay_gain.dart';
import 'handed_out_urls.dart';
import 'load_failure_guard.dart';
import 'mpv_append.dart';
import 'mpv_equalizer.dart';
import 'mpv_log_filter.dart';
import 'mpv_options.dart';
import 'mpv_playlist_tracker.dart';
import 'mpv_replay_gain.dart';
import 'mpv_resume.dart';
import 'mpv_seek_hold.dart';
import 'remote_load_hook.dart';
import 'remote_open_coordinator.dart';

part 'media_kit_engine_remote.dart';
part 'media_kit_engine_tail.dart';
part 'media_kit_engine_speed.dart';

final _log = Logger('MediaKitEngine');

class _PlayerMpvConsole implements MpvConsole {
  const _PlayerMpvConsole(this._native);
  final NativePlayer _native;

  @override
  Future<void> set(String name, String value) =>
      _native.setProperty(name, value);

  @override
  Future<String> get(String name) => _native.getProperty(name);

  @override
  Future<void> command(List<String> args) => _native.command(args);
}

/// [AudioEngine] on media_kit (libmpv).
///
/// mpv's playlist is `[current, next]`. media_kit keeps `keep-open=yes`: at
/// the end of the last entry mpv stays on it with `eof-reached` instead of
/// going idle, and media_kit's own completion handling relies on that, so it
/// is left alone. `keep-open-pause` is off: mpv stays unpaused there while the
/// tail plays out, and [EngineEnded] is held back until then (see
/// `media_kit_engine_tail.dart`). All bookkeeping is in
/// [MpvPlaylistTracker]; this class reads fresh values from mpv (never
/// `player.state.playlist`, which lags) and does the commands.
///
/// Resume of a local file: it opens paused without a start offset, then one
/// seek moves it (see [seekToResume]). An entry appended with a raw `loadfile`
/// has no media_kit counterpart; its lookup in `on_load` is out of range and
/// swallowed there, which is harmless because only `open` (which resets
/// media_kit's list) ever reloads an entry.
///
/// Remote streams (URLs the app handed out, see `remote_playback.dart`): the
/// options are resolved by [RemoteOpenCoordinator] before `loadfile`, outside
/// the command chain, so Pause / Seek / Stop never wait behind a slow open.
/// The `on_load` hook only applies the pins resolved beforehand and refuses
/// anything it cannot vouch for; it never waits and never sends a command.
class MediaKitEngine implements AudioEngine, MpvConsole {
  MediaKitEngine({
    Player? player,
    MpvConsole? mpv,
    RemotePlayback remote = const NoRemotePlayback(),
    this.remoteCache = const {},
    this.audioOutput = const {},
    @visibleForTesting RemoteOpenCoordinator? coordinator,
    this.disposeBound = const Duration(seconds: 5),
  }) : _player = mpv != null
           ? null
           : (player ??
                 Player(
                   configuration: const PlayerConfiguration(
                     logLevel: MPVLogLevel.warn,
                   ),
                 )),
       _open = coordinator ?? RemoteOpenCoordinator(remote.openOptionsFor) {
    final p = _player;
    if (p != null) {
      final native = p.platform as NativePlayer;
      _native = native;
      _mpv = _PlayerMpvConsole(native);
      // A rejected mpv command does not throw: it only shows in mpv's log.
      // `stream.error` repeats part of this stream, so it is not listened to.
      _subs.add(p.stream.log.listen(_logMpv));
      native.onLoadHooks.add(_onLoad);
    } else {
      _native = null;
      _mpv = mpv!;
    }
  }

  /// Per-file demuxer cache caps for remote entries (option name to bytes).
  final Map<String, int> remoteCache;

  /// Audio output options of this platform, set before the first open.
  final Map<String, String> audioOutput;

  final _logFilter = MpvLogFilter();
  final RemoteOpenCoordinator _open;
  final _slots = HandedOutSlots();
  final _speeds = _FileSpeeds();
  final _tail = _Tail();

  /// Local paths whose demuxer is pinned, oldest first. A replaced next keeps
  /// its entry: mpv may still be opening it.
  final _formats = <String, String>{};
  static const _formatsKept = 8;

  /// Longest wait for each part of the teardown.
  final Duration disposeBound;

  /// Bumped by every load, stop and dispose: a remote launch that started
  /// before a newer one must not put its slot into mpv.
  int _loadGen = 0;
  bool _initDone = false;

  /// Refusal codes set by the hook, keyed by load, consumed once.
  final _codes = <EngineToken, String>{};

  /// The current entry was loaded with a raw `loadfile`: media_kit's own
  /// state is stale, so Play unpauses mpv directly.
  bool _rawCurrent = false;

  void _logMpv(PlayerLog l) {
    final lines = _logFilter.accept(
      level: l.level,
      prefix: l.prefix,
      text: l.text,
      nowMs: DateTime.now().millisecondsSinceEpoch,
    );
    for (final line in lines) {
      _log.warning(line);
    }
  }

  final Player? _player;
  late final NativePlayer? _native;
  late final MpvConsole _mpv;
  final _tracker = MpvPlaylistTracker();
  final _events = StreamController<EngineEvent>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final _sounding = StreamController<bool>.broadcast();
  bool? _lastSounding;
  bool _coreIsIdle = false;
  final _subs = <StreamSubscription<Object?>>[];
  // reuse-ok: serial-chain: engine command chain, kept apart from SerialChain
  Future<void> _chain = Future.value();
  Future<void>? _started;
  bool _disposed = false;
  bool _wantPlay = false;

  /// The last file ended: media_kit's `completed` flag may still be set, so
  /// Play unpauses mpv directly (its own `play()` would seek to entry 0).
  bool _afterEnd = false;

  @visibleForTesting
  bool get afterEndForTest => _afterEnd;

  bool _polling = false;
  bool _pollAgain = false;

  /// The append of the next entry, held until the current one has opened: mpv
  /// would go on to the next by itself when the current cannot open, and the
  /// next would be heard while the failure is still being looked at.
  Future<void> Function()? _heldAppend;

  /// True while the current entry may still fail to open.
  bool _mustHold(MpvSnapshot s) =>
      _tracker.currentToken != null && !_tracker.currentLoaded && !s.eofReached;

  static const _observed = [
    'playlist-playing-pos',
    'playlist-count',
    'duration',
    'idle-active',
    'eof-reached',
  ];

  /// mpv's `core-idle` is "no sound now" (paused, opening, starved). It has
  /// its own listener: the command chain may be busy with a slow load.
  static const _coreIdle = 'core-idle';

  @visibleForTesting
  void coreIdleForTest(String value) => _onCoreIdle(value);

  void _onCoreIdle(String value) {
    _coreIsIdle = value == 'yes';
    _publishSounding();
  }

  void _publishSounding() {
    // At the end mpv calls itself idle while the tail is still being heard.
    final now = !_coreIsIdle || _tail.pending != null;
    if (_disposed || now == _lastSounding) return;
    _lastSounding = now;
    if (now) _tracker.markPlayed();
    if (!_sounding.isClosed) _sounding.add(now);
  }

  Future<T?> _run<T>(Future<T> Function() task, {bool rethrows = false}) {
    final c = Completer<T?>();
    // reuse-ok: serial-chain: engine command chain, kept apart from SerialChain
    _chain = _chain.then((_) async {
      if (_disposed) {
        c.complete(null);
        return;
      }
      try {
        c.complete(await task());
      } on Object catch (e, st) {
        _log.warning('engine command failed: ${e.runtimeType}', e, st);
        if (rethrows) {
          c.completeError(e, st);
        } else {
          c.complete(null);
        }
      }
    });
    return c.future;
  }

  /// Runs the `on_load` hook once, for tests that drive it with a scripted
  /// console.
  @visibleForTesting
  Future<HookOutcome> runLoadHookForTest() => _runHook();

  Future<void> _start() => _started ??= () async {
    // Logs only: a hung init is visible, never acted on.
    final clock = Stopwatch()..start();
    final dog = Timer(_initWarnAfter, () {
      _log.warning('player init not done after ${_initWarnAfter.inSeconds} s');
    });
    try {
      await applyMpvOptions(this, output: audioOutput);
      final native = _native;
      if (native != null) {
        for (final p in _observed) {
          await native.observeProperty(p, (_) async => _poke());
        }
        await native.observeProperty(_coreIdle, (v) async => _onCoreIdle(v));
      }
      final player = _player;
      if (player != null) {
        _subs.add(player.stream.position.listen(_tail.heard));
        _subs.add(
          player.stream.playing.listen((p) {
            if (!_disposed && !_eof) _playing.add(p);
          }),
        );
      }
      _initDone = true;
    } finally {
      dog.cancel();
      if (clock.elapsed > _initWarnAfter) {
        _log.info('player init took ${clock.elapsedMilliseconds} ms');
      }
    }
  }();

  static const _initWarnAfter = Duration(seconds: 10);

  bool _eof = false;

  @override
  Future<void> set(String name, String value) => _mpv.set(name, value);

  @override
  Future<String> get(String name) => _mpv.get(name);

  @override
  Future<void> command(List<String> args) => _mpv.command(args);

  /// Reads one mpv snapshot and processes any resulting transitions on the
  /// command chain. Used by property observers and direct engine tests.
  Future<void> poll() => _run(_pollLoop);

  @visibleForTesting
  void pokeForTest() => _poke();

  @visibleForTesting
  void heardForTest(Duration position) => _tail.heard(position);

  @visibleForTesting
  void Function()? afterPollLoopForTest;

  /// A property changed: read a snapshot and act, once at a time. Bursts
  /// collapse into one more read.
  void _poke() {
    if (_disposed) return;
    if (_polling) {
      _pollAgain = true;
      return;
    }
    _polling = true;
    _run(_pollLoop).whenComplete(() {
      _polling = false;
      if (_pollAgain && !_disposed) _poke();
    });
  }

  Future<void> _pollLoop() async {
    do {
      _pollAgain = false;
      await _poll();
    } while (_pollAgain && !_disposed);
    afterPollLoopForTest?.call();
  }

  Future<MpvSnapshot> _snapshot() async {
    final pos = await tryInt('playlist-playing-pos') ?? -1;
    final count = await tryInt('playlist-count') ?? 0;
    final idle = (await tryGet('idle-active')) == 'yes';
    final eof = (await tryGet('eof-reached')) == 'yes';
    final seconds = await tryDouble('duration');
    final id = pos >= 0 ? await tryInt('playlist/$pos/id') : null;
    _eof = eof;
    return MpvSnapshot(
      playingPos: pos,
      playingId: id,
      count: count,
      idle: idle,
      eofReached: eof,
      duration: seconds == null
          ? null
          : Duration(microseconds: (seconds * 1e6).round()),
    );
  }

  Future<void> _poll() async {
    final s = await _snapshot();
    final events = _tracker.onSnapshot(s);
    if (_tracker.needsPlaylistNext(s)) {
      await command(['playlist-next']);
      if (_wantPlay) await _unpause();
    }
    for (var i = _tracker.entriesToTrim(s); i > 0; i--) {
      await command(['playlist-remove', '0']);
    }
    _emit(events);
    if (_tracker.currentToken == null) _heldAppend = null;
    final held = _heldAppend;
    // A file that reports no length has opened once it reaches its end.
    if (held != null && (_tracker.currentLoaded || s.eofReached)) {
      _heldAppend = null;
      await held();
    }
  }

  /// Bookkeeping that follows an event: a promoted entry drops the slots of
  /// earlier loads; a failure carries the code the hook recorded for it.
  EngineEvent _mapEvent(EngineEvent e) {
    switch (e) {
      case EngineAdvanced(:final token):
        // Start of the gapless window; the matching end is logged by
        // MpvReplayGain once the ReplayGain options of the new file are set.
        _log.fine(
          'replaygain-window: advance at '
          '${DateTime.now().microsecondsSinceEpoch}',
        );
        _slots.promoteTo(token);
        _speeds.promote(token);
        return e;
      case EngineFailed(:final token, :final message):
        // Before the event is out: the answer to it may load the same URL.
        if (_slots.urlOf(token) case final url?) _open.abandonNextFor(url);
        final code = _codes.remove(token);
        return code == null ? e : EngineFailed(token, message, code: code);
      default:
        return e;
    }
  }

  Future<int?> _idOfIndex(int index) async => tryInt('playlist/$index/id');

  @override
  Future<void> load(
    EngineMedia current, {
    EngineMedia? next,
    required bool play,
    Duration start = Duration.zero,
  }) {
    // A new load starts from "unknown": the controller forgets the sound too,
    // so the first value after it must not be filtered as a repeat.
    _lastSounding = null;
    _heldAppend = null;
    _dropTail();
    _speeds.load(current, next, _open.next);
    _noteFormat(current);
    _noteFormat(next);
    if (current.remote) {
      return _loadRemote(current, next: next, play: play, start: start);
    }
    // A local load replaces everything: pending remote opens are given up now
    // (a remote next with the same URL keeps its resolve).
    _loadGen++;
    _open.abandonCurrentExceptNext(
      next != null && next.remote ? canonicalUrl(next.uri) : null,
    );
    _slots.clear();
    _codes.clear();
    return _run(
      () => guardLoad(
        current: current,
        emit: (e) => _emit([e]),
        onFailed: _tracker.reset,
        body: () async {
          await _start();
          _tracker.reset();
          _heldAppend = null;
          _afterEnd = false;
          _rawCurrent = false;
          _wantPlay = play;
          final uri = current.uri;
          if (_player case final p?) {
            await p.open(Media(uri), play: false);
          } else {
            await set('pause', 'yes');
            await command(['loadfile', uri, 'replace']);
          }
          final id = await _idOfIndex(0);
          if (id == null) throw StateError('mpv has no entry after open');
          _tracker.startLoad(current.token, id);
          await seekToResume(this, start, disposed: () => _disposed);
          await _setNext(next);
          if (play) {
            if (_player case final p?) {
              await p.play();
            } else {
              await _unpause();
            }
          }
          await _poll();
        },
      ),
    );
  }

  @override
  Future<void> setNext(EngineMedia? next) {
    _heldAppend = null;
    _speeds.replaceNext(next, _open.next);
    _noteFormat(next);
    // A replaced or cleared next is given up at the call, not when the chain
    // gets to it (the same URL keeps its resolve). This also covers a next
    // kept by a waiting current open, which would otherwise be appended later.
    _open.abandonNextExcept(next != null && next.remote ? _urlOf(next) : null);
    if (_open.onSetNext(next)) return Future.value(); // handed after the open
    return _run(() => _setNext(next));
  }

  void _noteFormat(EngineMedia? media) {
    if (media == null || media.remote) return;
    _formats.remove(media.path);
    final format = media.format;
    if (format == null) return;
    _formats[media.path] = format;
    if (_formats.length > _formatsKept) _formats.remove(_formats.keys.first);
  }

  /// The format of what mpv calls [path]: the path itself or its file URI.
  /// The paths handed out are never decoded: "%20" in one of them is literal.
  String? _formatOf(String path) =>
      _formats[path] ?? _formats[_plainPath(path)];

  Future<void> _setNext(EngineMedia? next) async {
    _heldAppend = null;
    // mpv may already have moved to the old next: promote first.
    final s = await _snapshotAndPromote();
    if (next != null && next.remote) {
      // The old next leaves mpv now; the new one is appended once its options
      // are in hand (see _handNext), never earlier.
      await _dropNext(s);
      _keepOnlyCurrentSlot();
      final pending = _open.beginNext(next.token, _urlOf(next));
      unawaited(_handNext(pending, next));
      return;
    }
    // No remote next any more: a still-pending one must not be appended.
    _open.abandonNextExcept(null);
    if (next != null && _mustHold(s)) {
      await _dropNext(s);
      _keepOnlyCurrentSlot();
      _heldAppend = () async {
        await _applyNext(next, await _snapshotAndPromote());
        _keepOnlyCurrentSlot();
      };
      return;
    }
    await _applyNext(next, s);
    _keepOnlyCurrentSlot();
  }

  Future<MpvSnapshot> _snapshotAndPromote() async {
    final s = await _snapshot();
    _emit(_tracker.onSnapshot(s));
    return s;
  }

  /// Slots of a next that left mpv are dropped (and abandoned).
  void _keepOnlyCurrentSlot() {
    final cur = _tracker.currentToken;
    if (cur != null) _slots.promoteTo(cur);
  }

  String _urlOf(EngineMedia m) => m.remote ? canonicalUrl(m.uri) : m.uri;

  Future<void> _dropNext(MpvSnapshot s) async {
    if (_tracker.nextMpvId == null) return;
    if (s.count > s.playingPos + 1) {
      await command(['playlist-remove', '${s.playingPos + 1}']);
    }
    _tracker.clearNext();
  }

  /// Appends [next] (local, or remote with its slot already added) after the
  /// current entry and registers it, or removes the stale next when [next] is
  /// null. [first] is the snapshot taken (and promoted) just before.
  Future<void> _applyNext(EngineMedia? next, MpvSnapshot first) async {
    var s = first;
    final hadNext = _tracker.nextMpvId != null;
    if (next != null) {
      final appended = await appendEntry(
        this,
        _urlOf(next),
        currentId: _tracker.currentMpvId,
      );

      // mpv may have advanced to the old next while the append was in flight:
      // feed the fresh snapshot to the tracker so it promotes before any
      // next-state decision below.
      s = await _snapshot();
      _emit(_tracker.onSnapshot(s));

      if (s.idle) {
        // mpv went idle while the append was in flight: drop it.
        if (s.count > 0) await command(['playlist-clear']);
        _tracker.clearNext();
        return;
      }
      if (appended == null) {
        // Not appended (already logged): the current entry plays fine, so it
        // is not failed. No next is handed; at its end the controller loads
        // the following entry instead of a gapless advance. Whatever mpv
        // holds after the playing entry (a stale next, or an append that
        // landed but could not be verified) would advance untracked: remove it.
        await removeEntriesAfter(this, s.playingPos);
        _tracker.clearNext();
        return;
      }

      final count = appended.count;
      // Re-evaluated after promotion: false if mpv already moved onto the old
      // next (it is then the playing entry, not a stale one to remove).
      final staleNextRemains = _tracker.nextMpvId != null;
      // Remove the previous next only after the new one is in (a playlist
      // never goes empty behind the playing entry).
      if (staleNextRemains && s.playingPos + 1 < count - 1) {
        await command(['playlist-remove', '${s.playingPos + 1}']);
      }
      _tracker.registerNext(next.token, appended.id);
      s = await _snapshot();
      if (_tracker.needsPlaylistNext(s)) {
        // The file ended before the append: step on, and unpause if asked.
        await command(['playlist-next']);
        if (_wantPlay) await _unpause();
      }
    } else if (hadNext) {
      if (s.count > s.playingPos + 1) {
        await command(['playlist-remove', '${s.playingPos + 1}']);
      }
      _tracker.clearNext();
    }
  }

  /// Unpauses mpv directly. After `playlist-next` at the end of a file,
  /// media_kit's `play()` would seek to the first playlist entry while its
  /// `completed` flag is still set, so it is not used here.
  Future<void> _unpause() => set('pause', 'no');

  void _emit(List<EngineEvent> events) {
    for (final e in events) {
      if (e is EngineEnded) {
        _afterEnd = true;
        // The end [_stopEndedOutput] seeked back to: already reported.
        if (e.token == _tail.flushed) continue;
        // Waiting from here on: a pause already queued must see it.
        _tail.pending = e;
        _publishSounding();
        unawaited(_run(() => _reportEnd(e)));
      } else if (!_events.isClosed) {
        _events.add(_mapEvent(e));
      }
    }
  }

  @override
  Future<void> play() {
    if (_open.onPlayPause(true)) {
      _wantPlay = true; // the waiting open starts playing when it loads
      return Future.value();
    }
    return _run(() async {
      _wantPlay = true;
      final p = _player;
      if (_afterEnd || _rawCurrent || p == null) {
        await _unpause();
      } else {
        await p.play();
      }
    });
  }

  @override
  Future<void> pause() {
    if (_open.onPlayPause(false)) {
      _wantPlay = false;
      return Future.value();
    }
    return _run(() async {
      _wantPlay = false;
      if (_player case final p?) {
        await p.pause();
      } else {
        await set('pause', 'yes');
      }
      await _stopEndedOutput();
    }, rethrows: true);
  }

  @override
  Future<void> stop() {
    _lastSounding = null;
    _abandonRemote();
    return _run(() async {
      _wantPlay = false;
      _tracker.reset();
      _heldAppend = null;
      _rawCurrent = false;
      await _stopMpv();
    });
  }

  Future<void> _stopMpv() async {
    if (_player case final p?) {
      await p.stop();
    } else {
      await command(['stop']);
    }
  }

  /// Gives up every pending remote open and drops every slot, at the call
  /// (never queued behind a command that may be blocked).
  void _abandonRemote() {
    _loadGen++;
    _heldAppend = null;
    _dropTail();
    _open.abandonAll();
    _speeds.clear();
    _slots.clear();
    _codes.clear();
  }

  @override
  Future<void> seek(Duration position) {
    if (_open.onSeek(position)) {
      // The waiting open starts there; mpv has nothing loaded yet.
      if (!_events.isClosed) _events.add(EngineSeeked(position));
      return Future.value();
    }
    _dropTail();
    return _seekNow(position);
  }

  Future<void> _seekNow(Duration position) => _run(() async {
    if (!await _seekHold.loaded()) {
      // mpv has not opened the file yet and would reject the seek.
      await _seekHold.hold(position);
    } else {
      _seekHold.drop();
      await _sendSeek(position);
    }
    if (!_events.isClosed) _events.add(EngineSeeked(position));
  });

  Future<void> _sendSeek(Duration position) async {
    if (_player case final p?) {
      await p.seek(position);
    } else {
      final s = (position.inMicroseconds / 1e6).toStringAsFixed(3);
      await command(['seek', s, 'absolute']);
    }
    _eof = false;
    // A seek that lands on the end again must still report it.
    _dropTail();
    _tracker.rearmEnd();
    _poke();
  }

  late final _seekHold = SeekHold(
    mpv: this,
    generation: () => _loadGen,
    disposed: () => _disposed,
    run: (task) => _run(task),
    send: _sendSeek,
    current: () => _tracker.currentMpvId,
    entry: () async {
      final pos = await tryInt('playlist-playing-pos') ?? -1;
      return pos >= 0 ? tryInt('playlist/$pos/id') : null;
    },
  );

  late final _replayGain = MpvReplayGain(
    console: this,
    ready: () => _started ?? _run(_start),
    isDisposed: () => _disposed,
  );

  @override
  Future<void> setReplayGain(ReplayGainOptions options) =>
      _replayGain.apply(options);

  late final _equalizer = MpvEqualizer(
    console: this,
    ready: () => _started ?? _run(_start),
    isDisposed: () => _disposed,
  );

  @override
  Future<void> setEqualizer(EqualizerState state) => _equalizer.apply(state);

  @override
  Future<void> setVolume(double volume0to100) => _run(() async {
    final v = volume0to100.clamp(0, 100).toDouble();
    if (_player case final p?) {
      await p.setVolume(v);
    } else {
      await set('volume', '$v');
    }
  }, rethrows: true);

  @override
  Future<void> setSpeed(double speed, {double? next}) {
    final v = PlaybackSpeed.snap(speed);
    _speeds.update(v, next);
    return _run(() async {
      if (_player case final p?) {
        await p.setRate(v);
      } else {
        await set('speed', '$v');
      }
    });
  }

  @override
  Stream<EngineEvent> get events => _events.stream;

  @override
  Stream<Duration> get position =>
      _player?.stream.position ?? const Stream.empty();

  /// Informational. After a raw remote `loadfile` media_kit's own `playing`
  /// state stays false (`stop` disallows its state change and the raw unpause
  /// never re-allows it), so nothing may read this for a remote stream: the
  /// controller's intent decides.
  @override
  Stream<bool> get playing => _playing.stream;

  @override
  Stream<bool> get sounding => _sounding.stream;

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _equalizer.dispose();
    _abandonRemote();
    // Everything that may wait on the player is bounded together: a hung init
    // must not hang teardown. One warning, then it goes on.
    var hung = false;
    Future<void> bounded(Future<void> f) => f.timeout(
      disposeBound,
      onTimeout: () {
        if (!hung) {
          hung = true;
          _log.warning('engine teardown did not finish in time; going on');
        }
      },
    );
    final native = _native;
    // unobserveProperty waits for the player's init: skip it when init never
    // completed.
    if (native != null && _initDone) {
      for (final p in [..._observed, _coreIdle]) {
        try {
          await bounded(native.unobserveProperty(p));
        } on Object {
          // already gone
        }
      }
    }
    for (final s in _subs) {
      await bounded(s.cancel());
    }
    await bounded(_chain);
    final player = _player;
    if (player != null) await bounded(player.dispose());
    await _events.close();
    await _playing.close();
    await _sounding.close();
  }
}
