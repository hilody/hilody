import 'dart:async';

import '../../../foundation/async/cancel_token.dart';
import '../remote_open_coordinator.dart' show OpenClock, SystemOpenClock;
import '../stream_proxy/playthrough.dart';
import 'cache_session.dart';

/// Downloads the next song into the stream cache while nothing being played
/// needs the network; after it, what a song heard to its end still lacks.
///
/// It only sees the playbacks of the proxy. The next one is the stream the
/// engine holds open and has not asked a byte of.
class NextFiller {
  NextFiller({
    required this.allowed,
    Iterable<Stream<Object?>> changes = const [],
    this._clock = const SystemOpenClock(),
    this.settle = const Duration(seconds: 2),
  }) {
    _watched = [
      for (final change in changes)
        change.listen((_) => update(), onError: (Object _) {}),
    ];
  }

  /// Switched on, the cache takes songs and the network costs nothing.
  final bool Function() allowed;
  final OpenClock _clock;

  /// The player reads the end of some files first and then goes back, so a
  /// song is taken as fetched only once it has stayed so this long.
  final Duration settle;

  late final List<StreamSubscription<Object?>> _watched;
  final _live = <Playthrough>{};

  /// The last song heard to its end.
  CacheSession? _heard;

  CacheSession? _running;
  CancelToken? _cancel;
  Timer? _wait;
  var _closed = false;

  void watch(Playthrough p) {
    p.filler = this;
    _live.add(p);
    update();
  }

  void gone(Playthrough p) {
    if (!_live.remove(p)) return;
    final session = p.cacheSession;
    // A song that stores nothing, or a flattened stream, is never completed,
    // so it takes no other song's turn.
    if (p.sentToEnd &&
        !p.fromStore &&
        session != null &&
        session.total != null &&
        !session.slotted) {
      _heard = session;
    }
    update();
  }

  /// Something changed: stops the download at once when it has to give way,
  /// and schedules the one that may run.
  void update() {
    if (_closed) return;
    final job = _pick();
    if (_running != null && !identical(job, _running)) _stop();
    if (job == null) {
      _wait?.cancel();
      _wait = null;
    } else if (_running == null) {
      _wait ??= _clock.timer(settle, _start);
    }
  }

  CacheSession? _pick() {
    if (!allowed() || _live.any(_needsNetwork)) return null;
    CacheSession? next;
    for (final p in _live) {
      if (p.refs > 0 && !p.played && !p.fromStore && p.dead == null) {
        if (p.cacheSession case final session? when !session.fillTried) {
          next = session;
        }
      }
    }
    if (next != null) return next;
    final heard = _heard;
    return heard == null || heard.fillTried ? null : heard;
  }

  static bool _needsNetwork(Playthrough p) =>
      !p.opened.isCompleted || (p.played && !p.sentToEnd && !p.fromStore);

  void _start() {
    _wait = null;
    final job = _pick();
    if (job == null) return;
    final cancel = CancelToken();
    _running = job;
    _cancel = cancel;
    unawaited(
      job.fill(cancel).whenComplete(() {
        if (!identical(_cancel, cancel)) return;
        _running = _cancel = null;
        update();
      }),
    );
  }

  void _stop() {
    _cancel?.cancel();
    _running = _cancel = null;
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _stop();
    _wait?.cancel();
    for (final change in _watched) {
      unawaited(change.cancel());
    }
  }
}
