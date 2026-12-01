import 'dart:math' as math;
import 'dart:typed_data';

import 'body_stream.dart';
import 'proxy_refusal.dart';

export 'body_stream.dart' show BodyCut;

/// The bytes `from..end` of one playthrough, as a stream for one response.
///
/// First the sniffed head (from memory, or fetched again and checked against
/// its digest), then closed upstream chunks. Lifecycle, pause and failure
/// handling are in [BodyStream].
class BodyPump extends BodyStream {
  BodyPump(
    super.hub,
    super.p, {
    required super.from,
    required super.end,
    super.onClosed,
  });

  @override
  bool get whole => pos > end;

  @override
  Future<void> serve() async {
    final head = pos >= p.headLength || await _serveHead();
    while (head && !stopped && !p.ended && pos <= end) {
      if (!await _serveChunk()) break;
    }
  }

  Future<bool> _serveHead() async {
    var bytes = p.head;
    bytes ??= await src.refetchHead();
    if (bytes == null || stopped) return false;
    final from = pos;
    final upto = math.min(p.headLength, end + 1);
    await send(Uint8List.sublistView(bytes, from, upto));
    // The first body that took the whole head frees it.
    if (!stopped && from == 0 && upto == p.headLength) p.releaseHead();
    return !stopped;
  }

  Future<bool> _serveChunk() async {
    final to = math.min(pos + hub.limits.chunkBytes - 1, end);
    final open = await src.open(pos, to);
    if (open == null) return false;
    final n = await src.consume(open, to - pos + 1, send);
    src.closeHandle();
    if (n == 0) cut(src.refusal(ProxyRefusal.badAnswer));
    return n > 0;
  }
}
