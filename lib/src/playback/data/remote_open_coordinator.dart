import 'dart:async';

import 'package:logging/logging.dart';

import '../domain/audio_engine.dart';
import '../domain/remote_playback.dart';
import 'handed_out_urls.dart';
import 'mpv_log_filter.dart';

final _log = Logger('RemoteOpen');

/// Wait before the port is asked for a current entry, so a burst of skips
/// asks for the last one only.
const remoteOpenGrace = Duration(milliseconds: 300);

/// Longest wait for the options: the proxy's first-byte budget (41 s) plus a
/// 5 s margin, so the proxy's recorded failure always wins.
const remoteOpenWait = Duration(seconds: 46);

/// A failed or timed-out resolve is reused by a later load of the same URL
/// only this long (a longer-lived failure may be stale: the network is back).
const remoteFailureAdoptWindow = Duration(seconds: 10);

/// Time source of the coordinator, so tests drive it deterministically.
abstract interface class OpenClock {
  DateTime now();
  Timer timer(Duration delay, void Function() callback);
}

class SystemOpenClock implements OpenClock {
  const SystemOpenClock();

  @override
  DateTime now() => DateTime.now();

  @override
  Timer timer(Duration delay, void Function() callback) =>
      Timer(delay, callback);
}

typedef RemoteOptionsFor = Future<RemoteOpenOptions?> Function(
  Uri uri, {
  required Future<void> abandoned,
});

enum OpenResult { options, refused, timedOut, abandoned }

class OpenOutcome {
  const OpenOutcome(this.result, [this.options]);
  final OpenResult result;
  final RemoteOpenOptions? options;
}

/// One remote load (or hand-over) waiting for its options. The wait is here,
/// outside the engine's command chain: pause, seek and stop never queue
/// behind it.
class PendingOpen {
  PendingOpen._(this.token, this.url, this._clock, {required this.isNext});

  final OpenClock _clock;
  OpenResult? _result;
  DateTime? _doneAt;

  EngineToken token;

  /// Canonical URL.
  final String url;
  bool isNext;

  /// Taken over from calls made while the open waits (current only).
  bool play = false;
  Duration start = Duration.zero;
  EngineMedia? next;

  /// The engine put it into mpv's playlist (a slot owns the abandon signal
  /// from then on); such a resolve is never adopted by a later load.
  bool slotted = false;

  final _abandoned = Completer<void>();
  final _outcome = Completer<OpenOutcome>();
  Timer? _grace;
  Timer? _deadline;
  bool _cancelled = false;

  /// Given to the port; completed when the engine gives the open up.
  Completer<void> get abandonedSignal => _abandoned;
  Future<OpenOutcome> get outcome => _outcome.future;

  /// The engine gave this open up (a timeout is not that: its outcome stays
  /// adoptable, so a later load of the URL does not wait again).
  bool get isAbandoned => _cancelled;
  bool get isDone => _outcome.isCompleted;

  /// Whether a later load of the same URL may take this resolve over: not in
  /// mpv, not given up, and a failure only while it is fresh.
  bool reusable(DateTime now) {
    if (slotted || isAbandoned) return false;
    final r = _result;
    if (r == null || r == OpenResult.options) return true;
    return now.difference(_doneAt!) <= remoteFailureAdoptWindow;
  }

  /// Idempotent and synchronous: timers are cancelled and the signal is
  /// completed before it returns.
  void abandon() {
    _cancelled = true;
    _grace?.cancel();
    _deadline?.cancel();
    _grace = _deadline = null;
    if (!_abandoned.isCompleted) _abandoned.complete();
    _finish(const OpenOutcome(OpenResult.abandoned));
  }

  void _finish(OpenOutcome o) {
    if (_outcome.isCompleted) return;
    _result = o.result;
    _doneAt = _clock.now();
    _grace?.cancel();
    _deadline?.cancel();
    _grace = _deadline = null;
    _outcome.complete(o);
  }
}

/// Pending opens of at most one current and one next entry. Pure bookkeeping
/// plus cancellable timers; it never touches mpv.
class RemoteOpenCoordinator {
  RemoteOpenCoordinator(
    this._optionsFor, {
    this.grace = remoteOpenGrace,
    this.wait = remoteOpenWait,
    this.clock = const SystemOpenClock(),
  });

  final RemoteOptionsFor _optionsFor;
  final Duration grace;
  final Duration wait;
  final OpenClock clock;

  PendingOpen? current;
  PendingOpen? next;

  /// A new remote current. The older current is abandoned; a pending next with
  /// the same URL that is not in mpv yet is adopted (no grace, no second port
  /// call, its answer included), any other next is abandoned.
  PendingOpen beginCurrent(
    EngineToken token,
    String url, {
    required bool play,
    required Duration start,
    EngineMedia? next,
  }) {
    current?.abandon();
    current = null;
    final n = this.next;
    final now = clock.now();
    PendingOpen p;
    if (n != null && n.url == url && n.reusable(now)) {
      this.next = null;
      p = n..isNext = false;
    } else {
      // A next that is the same URL as the one handed along keeps its resolve.
      final keep =
          next != null &&
          next.remote &&
          n != null &&
          n.url == canonicalUrl(next.uri) &&
          n.reusable(now);
      if (!keep) {
        n?.abandon();
        this.next = null;
      }
      p = PendingOpen._(token, url, clock, isNext: false);
      _begin(p, grace);
    }
    p
      ..token = token
      ..play = play
      ..start = start
      ..next = next;
    return current = p;
  }

  /// A remote next, resolved at once (no grace). The same URL not yet in mpv
  /// keeps its resolve; any other older next is abandoned.
  PendingOpen beginNext(EngineToken token, String url) {
    final n = next;
    if (n != null && n.url == url && n.reusable(clock.now())) {
      return n..token = token;
    }
    n?.abandon();
    final p = PendingOpen._(token, url, clock, isNext: true);
    _begin(p, Duration.zero);
    return next = p;
  }

  /// Abandons the pending next unless it is for [keepUrl] (adoptable).
  void abandonNextExcept(String? keepUrl) {
    final n = next;
    if (n == null ||
        (keepUrl != null && n.url == keepUrl && n.reusable(clock.now()))) {
      return;
    }
    n.abandon();
    next = null;
  }

  /// [url] did not open. A next for it that is not in mpv yet may have joined
  /// that same playback, so a later load has to ask the port again.
  void abandonNextFor(String url) {
    if (next?.url != url) return;
    next!.abandon();
    next = null;
  }

  /// The engine acted on [p] (or dropped it): it no longer takes commands.
  void release(PendingOpen p) {
    if (identical(current, p)) current = null;
  }

  /// The engine put [p] into mpv: the slot owns its abandon signal now, so
  /// a later next must not abandon the track that is about to play.
  void releaseNext(PendingOpen p) {
    if (identical(next, p)) next = null;
  }

  /// Play / pause while the current open waits. True = taken over.
  bool onPlayPause(bool playing) {
    final c = current;
    if (c == null) return false;
    c.play = playing;
    return true;
  }

  /// A seek while the current open waits; becomes its start. True = taken.
  bool onSeek(Duration position) {
    final c = current;
    if (c == null) return false;
    c.start = position;
    return true;
  }

  /// A new next while the current open waits. True = taken over.
  bool onSetNext(EngineMedia? media) {
    final c = current;
    if (c == null) return false;
    c.next = media;
    return true;
  }

  /// A local load: the current open is given up; a next with the URL [keepUrl]
  /// keeps its resolve.
  void abandonCurrentExceptNext(String? keepUrl) {
    current?.abandon();
    current = null;
    abandonNextExcept(keepUrl);
  }

  /// Stop, dispose.
  void abandonAll() {
    current?.abandon();
    next?.abandon();
    current = next = null;
  }

  void _begin(PendingOpen p, Duration delay) {
    void ask() {
      p._grace = null;
      if (p.isAbandoned) return;
      p._deadline = clock.timer(wait, () {
        p._deadline = null;
        if (p.isDone) return;
        _log.warning('open wait ran out');
        if (!p._abandoned.isCompleted) p._abandoned.complete();
        p._finish(const OpenOutcome(OpenResult.timedOut));
      });
      Future<RemoteOpenOptions?> call;
      try {
        call = _optionsFor(Uri.parse(p.url), abandoned: p._abandoned.future);
      } on Object catch (e) {
        call = Future.error(e);
      }
      call.then(
        (o) => p._finish(
          o == null
              ? const OpenOutcome(OpenResult.refused)
              : OpenOutcome(OpenResult.options, o),
        ),
        onError: (Object e) {
          _log.warning('openOptionsFor failed: ${scrubPaths('$e')}');
          p._finish(const OpenOutcome(OpenResult.refused));
        },
      );
    }

    if (delay > Duration.zero) {
      p._grace = clock.timer(delay, ask);
    } else {
      ask();
    }
  }
}
