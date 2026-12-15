import 'dart:async';
import 'dart:typed_data';

import 'package:logging/logging.dart';

import '../../../../foundation/async/cancel_token.dart';
import '../../../../playback/data/stream_proxy/proxy_limits.dart';
import 'hls_segment_fetch.dart';
import 'hls_timing.dart' show HlsStartKind;

export 'hls_segment_fetch.dart' show SegmentCut, SegmentOk, SegmentRead;

final _log = Logger('online.proxy');

class _Flight {
  _Flight(this.token);

  final CancelToken token;
  final done = Completer<SegmentRead>();

  /// Cuts recorded when this fetch began.
  int cutsAtStart = 0;

  /// Bodies awaiting this fetch.
  int waiters = 0;
  void Function()? unlink;
}

/// The validated segments of one playthrough: single-flight per index, the
/// last few kept (LRU, by count and by bytes), a bounded number of fetches
/// in flight. One isolate, no locks: every state change sits between awaits.
///
/// Each fetch has its own token, linked to [parent] (the playthrough's) and
/// unlinked when the fetch is over. A body asks for the budget with
/// `takeRequest`: the body that starts a fetch pays for its requests.
class SegmentStore {
  SegmentStore(
    this._fetch,
    this._limits,
    this._parent, {
    this.onThrow,
    this.onFetched,
    this.cuts,
  });

  /// The playthrough's cut count; a fetch remembers it from its start.
  final int Function()? cuts;

  final SegmentFetch _fetch;
  final ProxyLimits _limits;
  final CancelToken _parent;

  /// The cut a fetch that threw becomes (recorded by the body that waited);
  /// null leaves it a silent cut.
  final SegmentCut Function()? onThrow;

  /// Called when a segment arrived from upstream (not when one is read from
  /// memory): the playthrough counts it as feeding the stream.
  final void Function()? onFetched;

  final _kept = <int, Uint8List>{};
  final _keptCuts = <int, int>{};
  final _flights = <int, _Flight>{};
  var _keptBytes = 0;
  var _disposed = false;

  int get keptCount => _kept.length;
  int get keptBytes => _keptBytes;
  int get inFlight => _flights.length;

  /// Whether segment [k] is in memory.
  bool has(int k) => _kept.containsKey(k);

  int? _lastStart;

  /// How a body that starts at slot [k] relates to the body before it: the
  /// first is the open, the same or the next slot is read-ahead, any other
  /// slot is a seek. Called for every slot a body serves, so the next call
  /// compares with the slot just before it. Rare edge: after a seek the old
  /// body may still demand its own m + 1, which can read as a seek once.
  HlsStartKind startKind(int k) {
    final last = _lastStart;
    _lastStart = k;
    if (last == null) return HlsStartKind.opening;
    return k == last || k == last + 1 ? HlsStartKind.next : HlsStartKind.seek;
  }

  /// Segment [k], from memory, from the fetch in flight or from a new one.
  /// [giveUp] (the body's token) stops the wait, not the fetch: a fetch no
  /// body awaits is what a later demand may cancel.
  Future<SegmentRead> demand(
    int k, {
    bool Function()? takeRequest,
    CancelToken? giveUp,
  }) async {
    if (_disposed) return const SegmentCut.cancelled();
    final kept = _kept.remove(k);
    if (kept != null) {
      _kept[k] = kept; // most recent last
      return SegmentOk(kept, cuts: _keptCuts[k] ?? 0);
    }
    final flight = _flights[k] ?? _start(k, takeRequest, force: true)!;
    flight.waiters++;
    var counted = true;
    void leave() {
      if (counted) flight.waiters--;
      counted = false;
    }

    final answer = Completer<SegmentRead>();
    void finish(SegmentRead r) {
      leave();
      if (!answer.isCompleted) answer.complete(r);
    }

    final unlink = giveUp?.listen(() => finish(const SegmentCut.cancelled()));
    unawaited(flight.done.future.then(finish));
    try {
      return await answer.future;
    } finally {
      unlink?.call();
      leave();
    }
  }

  /// Starts segment [k] in the background when nothing has it. A failure is
  /// dropped: the demand that needs the segment decides what to do. Returns
  /// the fetch's result, or null when nothing was started.
  Future<SegmentRead>? prefetch(int k, {bool Function()? takeRequest}) {
    if (_disposed || _kept.containsKey(k) || _flights.containsKey(k)) {
      return null;
    }
    final flight = _start(k, takeRequest, force: false);
    if (flight == null) return null;
    final done = flight.done.future;
    unawaited(
      done.then((r) {
        if (r is SegmentCut && r.failure != null) {
          _log.fine('prefetch failed ${r.failure!.code ?? r.failure!.kind}');
        }
      }),
    );
    return done;
  }

  _Flight? _start(int k, bool Function()? takeRequest, {required bool force}) {
    if (_flights.length >= _limits.segmentFetches) {
      // Room is made from fetches no body awaits, the oldest first.
      final idle = _flights.entries
          .where((e) => e.value.waiters == 0)
          .firstOrNull;
      if (idle != null) {
        _flights.remove(idle.key);
        idle.value.token.cancel();
      } else if (!force) {
        return null;
      }
    }
    final flight = _Flight(CancelToken());
    flight.unlink = _parent.listen(flight.token.cancel);
    flight.cutsAtStart = cuts?.call() ?? 0;
    _flights[k] = flight;
    unawaited(_run(k, flight, takeRequest));
    return flight;
  }

  Future<void> _run(int k, _Flight flight, bool Function()? take) async {
    SegmentRead result;
    try {
      result = await _fetch(k, cancel: flight.token, takeRequest: take);
    } on Object catch (e) {
      _log.warning('segment fetch threw (${e.runtimeType})');
      result = onThrow?.call() ?? const SegmentCut.cancelled();
    }
    flight.unlink?.call();
    if (identical(_flights[k], flight)) _flights.remove(k);
    if (_disposed || flight.token.isCancelled) {
      result = const SegmentCut.cancelled();
    } else if (result is SegmentOk) {
      result = SegmentOk(result.bytes, cuts: flight.cutsAtStart);
      _keep(k, result.bytes, flight.cutsAtStart);
      onFetched?.call();
    }
    flight.done.complete(result);
  }

  void _keep(int k, Uint8List bytes, int cutsAtStart) {
    _keptBytes -= _kept.remove(k)?.length ?? 0;
    _kept[k] = bytes;
    _keptCuts[k] = cutsAtStart;
    _keptBytes += bytes.length;
    while (_kept.length > 1 &&
        (_kept.length > _limits.segmentsKept ||
            _keptBytes > _limits.segmentStoreBytes)) {
      final oldest = _kept.keys.first;
      _keptBytes -= _kept.remove(oldest)!.length;
      _keptCuts.remove(oldest);
    }
  }

  /// Cancels every fetch and drops what is kept; later results are dropped.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final f in _flights.values.toList()) {
      f.token.cancel();
    }
    _kept.clear();
    _keptCuts.clear();
    _keptBytes = 0;
  }
}
