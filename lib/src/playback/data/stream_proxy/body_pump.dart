import 'dart:math' as math;
import 'dart:typed_data';

import 'body_stream.dart';
import 'attempt.dart';
import 'pump_source.dart';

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
    final head = p.sequential || pos >= p.headLength || await _serveHead();
    while (head && !stopped && !p.ended && pos <= end) {
      if (!await _serveChunk()) break;
    }
  }

  Future<bool> _serveHead() async {
    var bytes = p.head;
    bytes ??= await src.refetchHead(recover);
    if (bytes == null || stopped) return false;
    final from = pos;
    final upto = math.min(p.headLength, end + 1);
    final sink = p.headFromStore ? sendStored : send;
    await sink(Uint8List.sublistView(bytes, from, upto));
    // The first body that took the whole head frees it.
    if (!stopped && from == 0 && upto == p.headLength) p.releaseHead();
    return !stopped;
  }

  /// One closed chunk from [pos], reconnected at the byte reached after a
  /// failure. The client must be reading before an upstream connection is
  /// opened, so none idles through a pause.
  Future<bool> _serveChunk() => recover.run(() async {
    await waitResumed();
    if (stopped) return const AttemptOver();
    final to = math.min(pos + hub.limits.chunkBytes - 1, end);
    final cuts = p.cuts;
    final o = await src.open(pos, to);
    final chunk = o.chunk;
    if (chunk == null) return o.stop!;
    if (!chunk.fromStore) reached(cuts);
    final limit = (chunk.handle.rangeHonoured ? to : end) - pos + 1;
    final sink = chunk.fromStore ? sendStored : send;
    final r = await src.consume(chunk, limit, sink);
    src.closeHandle();
    return r.end;
  });
}
