import 'dart:typed_data';

import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/result.dart';
import '../stream_cache/cache_session.dart';
import 'upstream_opener.dart';

/// An opener that stores what [inner] delivers in the [session] of the
/// playback.
class CachedOpener implements UpstreamOpener {
  const CachedOpener(this.session, this.inner);

  final CacheSession session;
  final UpstreamOpener inner;

  @override
  Future<BodyResult<ChunkResult>> open(
    UpstreamTarget target,
    int start,
    int? end, {
    required CancelToken cancel,
    required Duration deadline,
    bool Function()? takeRequest,
  }) async {
    final result = await inner.open(
      target,
      start,
      end,
      cancel: cancel,
      deadline: deadline,
      takeRequest: takeRequest,
    );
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
