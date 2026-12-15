import 'dart:math' as math;
import 'dart:typed_data';

import '../../../../playback/data/stream_proxy/attempt.dart';
import '../../../../playback/data/stream_proxy/body_stream.dart';
import '../../../../playback/data/stream_proxy/proxy_refusal.dart';
import '../../../../playback/data/stream_proxy/pump_budget.dart';
import '../../../../playback/data/stream_proxy/pump_source.dart';
import '../../../../playback/data/stream_proxy/recover_action.dart';
import '../plugin_playthrough.dart' show HlsPlayback;
import 'flat_layout.dart';
import 'hls_segment_store.dart';
import 'hls_timing.dart';

/// The bytes `from..end` of a flattened HLS stream, for one response.
///
/// The layout header first, then slot by slot: the checked segment, the
/// 8-byte `free` header and zeros up to the slot size. The padding of a slot
/// never waits for the next segment; that one is only prefetched. A body
/// that starts mid-slot still needs the segment (its length places the
/// `free` header). Every segment demand goes through the body's recovery
/// loop, like a progressive chunk: backoff inside the silence deadline, a
/// refresh after a 403. Lifecycle, pause and the cut paths are in
/// [BodyStream].
class HlsBodyPump extends BodyStream {
  HlsBodyPump(
    super.hub,
    super.p, {
    required super.from,
    required super.end,
    super.onClosed,
  }) {
    _layout = p.hls!.layout;
    _store = p.segments!;
    final first = _layout.slotAt(pos) ?? 0;
    final last = _layout.slotAt(end) ?? _layout.segmentCount - 1;
    _budget = RequestBudget(
      hub.limits.hlsBodyBudget(math.max(0, last - first + 1)),
    );
  }

  // A swap of the links replaces `p.hls` whole; the layout is the same, so
  // the body keeps the one it started with.
  late final FlatLayout _layout;
  late final SegmentStore _store;

  /// Upstream requests this body may still cause (itself, not the playthrough:
  /// a far seek is a new body with a new budget). Never refilled.
  late final RequestBudget _budget;

  // Same grant as the progressive body (see `BodyStream.grantExtraTry`), on
  // the budget this body counts itself.
  @override
  void grantExtraTry() => _budget.grant(1 + hub.limits.maxRedirects);

  /// Retryable failures of the slot being served, since its last 403.
  int _transient = 0;

  /// Clock of this body until its first segment byte went out.
  HlsBodyTiming? _timing;

  @override
  bool get whole => pos > end;

  @override
  Future<void> serve() async {
    final layout = _layout;
    _timing = HlsBodyTiming();
    if (pos < layout.initLength) {
      final upto = math.min(layout.initLength, end + 1);
      await send(Uint8List.sublistView(layout.header, pos, upto));
    }
    while (!stopped && !p.ended && pos <= end) {
      final k = layout.slotAt(pos);
      if (k == null || !await _serveSlot(k)) return;
    }
  }

  bool get _gone => stopped || p.ended;

  Future<bool> _serveSlot(int k) async {
    final cached = _store.has(k);
    final kind = _store.startKind(k);
    Uint8List? got;
    _transient = 0;
    final ok = await recover.run(() async {
      await waitResumed();
      final stop = await src.admit();
      if (stop != null) return stop;
      final read = await deadline.within(
        _store.demand(k, takeRequest: _budget.take, giveUp: src.token),
      );
      if (_gone) return const AttemptOver();
      if (read case SegmentOk(:final bytes, :final cuts)) {
        reached(cuts);
        got = bytes;
        p.delivered = true;
        recover.progress();
        return const AttemptDone();
      }
      if (read case SegmentCut(failure: null)) return const AttemptOver();
      // A paused client has no deadline running: decide when it reads again.
      await waitResumed();
      if (_gone) return const AttemptOver();
      return _setback(read as SegmentCut?);
    });
    if (!ok) return false;
    final timing = _timing?..ready(k, kind: kind, cached: cached);
    _timing = null; // only the first slot of a body is timed
    if (k + 1 < _layout.segmentCount) {
      _store.prefetch(k + 1, takeRequest: _budget.take);
    }
    return _sendSlot(k, got!, timing);
  }

  /// The failed try as the recovery loop reads it. A null [cut] is the
  /// deadline passing first. The failure is about one segment, so a cut never
  /// kills the stream. Before the song is open a second retryable failure
  /// ends the body (the engine asks again), so a source that never answers
  /// does not load for minutes.
  Setback _setback(SegmentCut? cut) {
    final failure = cut?.failure ?? src.refusal(ProxyRefusal.timeout);
    final gen = cut?.gen ?? p.answerGen;
    final action = classifySetback(
      Setback(failure, gen: gen, transient: cut == null),
    );
    if (action == RecoverAction.retry) _transient++;
    if (action == RecoverAction.forbidden) _transient = 0;
    return Setback(
      failure,
      gen: gen,
      transient: cut == null,
      partial: true,
      spent:
          _budget.spent ||
          (!p.delivered && action == RecoverAction.retry && _transient > 1),
    );
  }

  Future<bool> _sendSlot(int k, Uint8List bytes, HlsBodyTiming? timing) async {
    final layout = _layout;
    final start = layout.slotStart(k);
    final stop = math.min(start + layout.slotSizeOf(k), end + 1) - start;
    final len = bytes.length;
    final read = hub.limits.readBytes;
    // The first piece of the body is sent alone so its time is the time to
    // the first byte, not to the end of the segment.
    Future<void> emit(Uint8List piece) async {
      final t = timing;
      if (t != null && piece.length > read) {
        timing = null;
        await send(Uint8List.sublistView(piece, 0, read));
        t.firstByte();
        await send(Uint8List.sublistView(piece, read));
        return;
      }
      await send(piece);
      timing?.firstByte();
      timing = null;
    }

    if (pos - start < math.min(len, stop)) {
      await emit(
        Uint8List.sublistView(bytes, pos - start, math.min(len, stop)),
      );
    }
    final free = layout.freeHeader(k, len);
    if (!stopped && pos - start < math.min(len + 8, stop)) {
      await emit(
        Uint8List.sublistView(
          free,
          pos - start - len,
          math.min(len + 8, stop) - len,
        ),
      );
    }
    while (!stopped && pos - start < stop) {
      await emit(
        Uint8List.sublistView(
          _zeros(read),
          0,
          math.min(read, stop - (pos - start)),
        ),
      );
    }
    return !stopped;
  }
}

Uint8List _zero = Uint8List(0);

/// One zero buffer shared by every body: padding is never copied.
Uint8List _zeros(int n) => _zero.length >= n ? _zero : _zero = Uint8List(n);
