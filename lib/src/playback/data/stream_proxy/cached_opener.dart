import 'dart:math' as math;
import 'dart:typed_data';

import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/result.dart';
import '../../domain/remote_playback.dart';
import '../stream_cache/cache_session.dart';
import '../stream_cache/stream_store.dart';
import 'media_sniff.dart';
import 'playthrough.dart';
import 'playthrough_sniff.dart';
import 'proxy_limits.dart';
import 'proxy_refusal.dart';
import 'upstream_opener.dart';

/// Opens [p] from the complete stored copy of its song, with the same format
/// check as an open from upstream. Null: there is none that passes, so the
/// caller opens it from upstream.
Future<OpenOutcome?> openStored(
  Playthrough p,
  String sourceName,
  ProxyLimits limits,
  Duration Function() left, {
  Set<String> allowed = pluginSniffFormats,
}) async {
  final session = p.cacheSession;
  if (session == null) return null;
  final stored = await session.useStored();
  if (p.token.isCancelled || p.closing) return const OpenFailed(null);
  if (!stored) return null;
  final failure = failureOfRefusal(
    ProxyRefusal.badAnswer,
    origin: p.origin,
    sourceName: sourceName,
  );
  final opener = CachedOpener(session, NoUpstreamOpener(failure), failure);
  final first = await opener.open(
    // Every byte comes from the copy.
    UpstreamTarget(Uri(), const {}),
    0,
    limits.chunkBytes - 1,
    cancel: p.token,
    deadline: left(),
  );
  OpenOutcome? out;
  if (first case Ok(value: final ChunkOpen open)) {
    out = await sniffPlaythrough(
      p,
      sourceName,
      open,
      opener,
      limits,
      left,
      allowed: allowed,
    );
    await open.handle.close();
  }
  if (p.token.isCancelled || p.closing) return const OpenFailed(null);
  if (out is OpenDone) {
    // The route's own target, not the placeholder above.
    p.target = null;
    return out;
  }
  // Out of time says nothing against the copy, and leaves none for upstream.
  if (out != null && left() <= Duration.zero && !session.broken) return out;
  session.discard();
  return null;
}

/// Serves what the [session] of the playback has stored, and stores what
/// [inner] delivers for the rest.
class CachedOpener implements UpstreamOpener {
  const CachedOpener(this.session, this.inner, this.fileFailure, {this.gen});

  final CacheSession session;
  final UpstreamOpener inner;

  /// What a failed read of the stored file is reported as. It never goes on
  /// over the network: the file there may be another one by now.
  final RemoteFailure fileFailure;

  /// The answer generation [inner] asks with; null for the opening answer.
  final int? gen;

  @override
  Future<BodyResult<ChunkResult>> open(
    UpstreamTarget target,
    int start,
    int? end, {
    required CancelToken cancel,
    required Duration deadline,
    bool Function()? takeRequest,
  }) async {
    if (session.broken) return Err(fileFailure);
    final spent = Stopwatch()..start();
    if (session.needsCheck(gen)) {
      final checked = await session.check(
        inner,
        target,
        start,
        gen: gen,
        short: failureOfRefusal(
          ProxyRefusal.stall,
          origin: fileFailure.origin,
          sourceName: fileFailure.sourceName,
        ),
        cancel: cancel,
        deadline: deadline,
        takeRequest: takeRequest,
      );
      if (checked case Err(:final error)) return Err(error);
    }
    final stored = await session.storedAt(start);
    if (stored != null) {
      final total = stored.total;
      final last = math.min(end ?? total - 1, stored.end - 1);
      final body = _StoredBody(this, stored.reader, start, last + 1, total);
      return Ok(ChunkOpen(body, start, last, total, target, fromStore: true));
    }
    // Ask only up to what is stored already.
    final next = session.nextStored(start);
    final short = next != null && (end == null || end >= next);
    final result = await inner.open(
      target,
      start,
      short ? next - 1 : end,
      cancel: cancel,
      deadline: deadline - spent.elapsed,
      takeRequest: takeRequest,
    );
    if (result case Ok(value: final ChunkOpen o)) session.seen(o.etag);
    // Another size is another file: none of it belongs in this copy.
    if (result case Ok(value: final ChunkOpen o)
        when o.total == session.total) {
      // A 200 sends the whole file, whatever start the chunk names.
      final from = o.handle.rangeHonoured ? o.start : 0;
      return Ok(
        ChunkOpen(
          _StoringBody(o.handle, session, from),
          o.start,
          o.end,
          o.total,
          o.target,
          etag: o.etag,
          endsAtStored: short && o.end == next - 1 && o.handle.rangeHonoured,
        ),
      );
    }
    return result;
  }
}

/// Hands every byte read to the session on its way to the client.
class _StoringBody implements UpstreamBody {
  _StoringBody(this._inner, this._session, this._at);

  final UpstreamBody _inner;
  final CacheSession _session;

  /// The file offset of the next byte.
  int _at;

  @override
  int get status => _inner.status;
  @override
  int? get totalLength => _inner.totalLength;
  @override
  bool get rangeHonoured => _inner.rangeHonoured;

  @override
  Future<BodyResult<UpstreamRead>> read({
    required int maxBytes,
    required Duration wait,
  }) async {
    final read = await _inner.read(maxBytes: maxBytes, wait: wait);
    if (read case Ok(value: (:final Uint8List bytes, isIdle: _, done: _))) {
      _session.add(_at, bytes);
      _at += bytes.length;
    }
    return read;
  }

  @override
  Future<void> close() => _inner.close();
}

class _StoredBody implements UpstreamBody {
  _StoredBody(
    this._opener,
    this._reader,
    this._at,
    this._stop,
    this.totalLength,
  );

  final CachedOpener _opener;
  final StreamReader _reader;
  int _at;
  final int _stop;

  @override
  final int totalLength;
  @override
  int get status => 206;
  @override
  bool get rangeHonoured => true;

  @override
  Future<BodyResult<UpstreamRead>> read({
    required int maxBytes,
    required Duration wait,
  }) async {
    if (_at >= _stop) {
      return Ok((bytes: Uint8List(0), isIdle: false, done: true));
    }
    final bytes = await _reader.read(_at, math.min(maxBytes, _stop - _at));
    // The playback ended and closed the reader: no fault of the file.
    if (_opener.session.closed) return const Err(null);
    if (bytes == null) {
      _opener.session.markBroken();
      return Err(_opener.fileFailure);
    }
    _at += bytes.length;
    return Ok((bytes: bytes, isIdle: false, done: false));
  }

  /// The reader belongs to the session.
  @override
  Future<void> close() async {}
}
