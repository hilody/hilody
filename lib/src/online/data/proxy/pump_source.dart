import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../../foundation/result.dart';
import '../../../playback/domain/remote_playback.dart';
import '../../../plugins/data/net/plugin_http_stream.dart';
import '../../../plugins/domain/net/cancel_token.dart';
import 'playthrough.dart';
import 'playthroughs.dart';
import 'proxy_refusal.dart';
import 'remote_failure_map.dart';
import 'upstream_chunk.dart';

/// The upstream side of one body: opens closed chunks and reads them.
///
/// It owns the body's [token] (linked to the playthrough's by the pump) and
/// the one open handle. Every `await` is followed by a [gone] check: a handle
/// that arrives after the body ended is closed. A failure goes to [cut]; a
/// method that returns null or -1 has either cut or been told to stop.
class PumpSource {
  PumpSource(
    this._hub,
    this._p, {
    required this.gone,
    required this.cut,
    required this.resumed,
    required int budget,
  }) : _left = budget;

  final Playthroughs _hub;
  final Playthrough _p;
  final bool Function() gone;
  final void Function(RemoteFailure failure, {bool record}) cut;

  /// Completes while the client is not pausing the body.
  final Future<void> Function() resumed;

  final token = CancelToken();
  PluginHttpStreamHandle? _handle;

  /// Upstream requests this body may still make.
  int _left;

  bool _takeRequest() => _left-- > 0;

  RemoteFailure refusal(ProxyRefusal why) => failureOfRefusal(
    why,
    installId: _p.installId,
    sourceName: _hub.installs.nameOf(_p.installId) ?? '',
  );

  /// Closes the handle and stops every request of this body.
  void abort() {
    token.cancel();
    closeHandle();
  }

  void closeHandle() {
    final h = _handle;
    _handle = null;
    if (h != null) unawaited(h.close());
  }

  /// Opens `from..to` of the stream, after the lock check and with one
  /// request of the budget, or null (cut, or the body is over).
  Future<ChunkOpen?> open(int from, int to) async {
    if (gone()) return null;
    // A lock or a drop is recorded by the check itself.
    if (!await _hub.servableNow(_p.url)) {
      if (!gone()) {
        // Recorded already by the check, unless nothing was found wrong.
        final known = _hub.memory.of(_p.url);
        cut(
          known ?? refusal(ProxyRefusal.gateUnavailable),
          record: known == null,
        );
      }
      return null;
    }
    final view = _hub.installs.view(_p.installId);
    final answer = _p.answer;
    if (gone()) return null;
    if (view == null || answer == null) {
      cut(refusal(ProxyRefusal.sourceRemoved));
      return null;
    }
    final origin = UpstreamTarget(answer.url, answer.headers);
    final result = await openChunk(
      from,
      to,
      start: _p.target ?? origin,
      origin: origin,
      site: view.site,
      client: _hub.http,
      limits: _hub.limits,
      cancel: token,
      takeRequest: _takeRequest,
      now: _hub.clock.now,
    );
    switch (result) {
      case Err(:final error):
        if (error != null && !gone()) cut(error);
        return null;
      case Ok(value: final ChunkOpen o):
        if (gone()) {
          unawaited(o.handle.close());
          return null;
        }
        if (o.total != _p.total) {
          // The splice guard: another file would corrupt the body.
          unawaited(o.handle.close());
          cut(refusal(ProxyRefusal.badAnswer));
          return null;
        }
        _p.target = o.target;
        _handle = o.handle;
        return o;
      case Ok(:final value):
        if (value is ChunkOpen) unawaited(value.handle.close());
        if (!gone()) cut(refusal(ProxyRefusal.badAnswer));
        return null;
    }
  }

  /// Reads at most [limit] bytes of [open] into [sink], stopping at the end
  /// of the answer. Returns the bytes read, or -1 when the body is over.
  Future<int> consume(
    ChunkOpen open,
    int limit,
    Future<void> Function(Uint8List bytes) sink,
  ) async {
    final handle = open.handle;
    final span = math.min(limit, open.end - open.start + 1);
    var got = 0;
    while (got < span) {
      await resumed();
      if (gone()) return -1;
      final read = await handle.read(
        maxBytes: math.min(_hub.limits.readBytes, span - got),
        wait: _hub.limits.stall,
      );
      // Our own close fails the read: that is no network failure.
      if (gone()) return -1;
      switch (read) {
        case Err(:final error):
          final failure = failureOfHttp(
            error,
            installId: _p.installId,
            sourceName: _hub.installs.nameOf(_p.installId) ?? '',
            opening: false,
          );
          if (failure != null) cut(failure);
          return -1;
        case Ok(:final value):
          if (value.isIdle) {
            cut(refusal(ProxyRefusal.timeout));
            return -1;
          }
          if (value.done) return got;
          final bytes = value.bytes.length > span - got
              ? Uint8List.sublistView(value.bytes, 0, span - got)
              : value.bytes;
          got += bytes.length;
          await sink(bytes);
          if (gone()) return -1;
      }
    }
    return got;
  }

  /// The head again, checked against the digest of what was sniffed. Null
  /// when the body is over or the bytes differ (that is a cut).
  Future<Uint8List?> refetchHead() async {
    final want = _p.headLength;
    final all = BytesBuilder(copy: false);
    while (all.length < want) {
      final from = all.length;
      final to = math.min(from + _hub.limits.chunkBytes, want) - 1;
      final open = await this.open(from, to);
      if (open == null) return null;
      final n = await consume(open, to - from + 1, (b) async => all.add(b));
      closeHandle();
      if (n < 0) return null;
      if (n == 0) {
        cut(refusal(ProxyRefusal.badAnswer));
        return null;
      }
    }
    final bytes = all.takeBytes();
    if (_p.headMatches(bytes)) return bytes;
    cut(refusal(ProxyRefusal.badAnswer));
    return null;
  }
}
