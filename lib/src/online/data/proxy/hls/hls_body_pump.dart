import 'dart:math' as math;
import 'dart:typed_data';

import '../body_stream.dart';
import '../playthrough.dart';
import '../playthroughs.dart';
import '../proxy_refusal.dart';
import 'hls_open.dart' show HlsFlat;
import 'hls_segment_store.dart';
import 'hls_timing.dart';

/// The bytes `from..end` of a flattened HLS stream, for one response.
///
/// The layout header first, then slot by slot: the checked segment, the
/// 8-byte `free` header and zeros up to the slot size. The padding of a slot
/// never waits for the next segment; that one is only prefetched. A body
/// that starts mid-slot still needs the segment (its length places the
/// `free` header). Lifecycle, pause and the cut paths are in [BodyStream];
/// its `src` only supplies this body's cancel token and refusal here.
class HlsBodyPump extends BodyStream {
  HlsBodyPump(
    Playthroughs hub,
    Playthrough p, {
    required int from,
    required int end,
    super.onClosed,
  }) : _flat = p.hls!,
       _store = p.segments!,
       super(hub, p, from: from, end: end) {
    final layout = _flat.layout;
    final first = layout.slotAt(from) ?? 0;
    final last = layout.slotAt(end) ?? layout.segmentCount - 1;
    _left = hub.limits.hlsBodyBudget(math.max(0, last - first + 1));
  }

  final HlsFlat _flat;
  final SegmentStore _store;

  /// Upstream requests this body may still cause (itself, not the playthrough:
  /// a far seek is a new body with a new budget).
  late int _left;

  bool _take() => _left-- > 0;

  /// Clock of this body until its first segment byte went out.
  HlsBodyTiming? _timing;

  @override
  bool get whole => pos > end;

  @override
  Future<void> serve() async {
    final layout = _flat.layout;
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

  /// The lock, drop and generation check the progressive source makes before
  /// every upstream request.
  Future<bool> _servable() async {
    if (_gone) return false;
    if (await hub.servableNow(p.url)) return !_gone;
    if (!_gone) {
      final known = hub.memory.of(p.url);
      cut(
        known ?? src.refusal(ProxyRefusal.gateUnavailable),
        record: known == null,
      );
    }
    return false;
  }

  Future<bool> _serveSlot(int k) async {
    if (!await _servable()) return false;
    final cached = _store.has(k);
    final kind = _store.startKind(k);
    final read = await _store.demand(k, takeRequest: _take, giveUp: src.token);
    if (_gone) return false;
    switch (read) {
      case SegmentCut(:final failure):
        if (failure != null) {
          if (failure.code == codeUnreachable) {
            p.noteUnreachable();
          } else {
            p.noteSetback();
          }
          cut(failure);
        }
        return false;
      case SegmentOk(:final bytes):
        // A kept segment came from nowhere: only an upstream one feeds.
        if (!cached) p.noteFed();
        final timing = _timing?..ready(k, kind: kind, cached: cached);
        _timing = null; // only the first slot of a body is timed
        if (k + 1 < _flat.layout.segmentCount) {
          _store.prefetch(k + 1, takeRequest: _take);
        }
        return _sendSlot(k, bytes, timing);
    }
  }

  Future<bool> _sendSlot(int k, Uint8List bytes, HlsBodyTiming? timing) async {
    final layout = _flat.layout;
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
