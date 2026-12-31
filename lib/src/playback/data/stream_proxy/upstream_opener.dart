import 'dart:typed_data';

import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/result.dart';
import '../../domain/remote_playback.dart';

/// A null failure denotes cancellation. The adapter classifies all other
/// transport and HTTP errors before returning them to the pump.
typedef BodyResult<T> = Result<T, RemoteFailure?>;

typedef UpstreamRead = ({Uint8List bytes, bool isIdle, bool done});

/// A pull stream with bounded reads, backpressure and explicit disposal.
abstract interface class UpstreamBody {
  int get status;
  int? get totalLength;
  bool get rangeHonoured;
  Future<BodyResult<UpstreamRead>> read({
    required int maxBytes,
    required Duration wait,
  });
  Future<void> close();
}

abstract interface class UpstreamOpener {
  Future<BodyResult<ChunkResult>> open(
    UpstreamTarget target,
    int start,
    int? end, {
    required CancelToken cancel,
    required Duration deadline,
    bool Function()? takeRequest,
  });
}

/// For a stream served from the stream cache alone: it has nothing to add.
class NoUpstreamOpener implements UpstreamOpener {
  const NoUpstreamOpener(this.failure);

  final RemoteFailure failure;

  @override
  Future<BodyResult<ChunkResult>> open(
    UpstreamTarget target,
    int start,
    int? end, {
    required CancelToken cancel,
    required Duration deadline,
    bool Function()? takeRequest,
  }) async => Err(failure);
}

/// Where a chunk request starts: the stream URL with the plugin's headers
/// (the first chunk), or the final URL of an earlier chunk with the headers
/// it was reached with ([cached]). Never printed: it can carry credentials.
class UpstreamTarget {
  const UpstreamTarget(this.url, this.headers, {this.cached = false});

  final Uri url;
  final Map<String, String> headers;
  final bool cached;

  @override
  String toString() => 'UpstreamTarget';
}

sealed class ChunkResult {
  const ChunkResult();
}

/// A validated response: the body to read covers `start..end` of [total] bytes.
/// [target] is where it came from, to start the next chunk with.
class OpenedChunk<H> extends ChunkResult {
  const OpenedChunk(
    this.handle,
    this.start,
    this.end,
    this.total,
    this.target, {
    this.fromStore = false,
    this.endsAtStored = false,
  });

  final H handle;
  final int start;
  final int end;
  final int total;
  final UpstreamTarget target;

  /// Read from the stream cache: it says nothing about the network.
  final bool fromStore;

  /// The request was cut short because what follows is in the stream cache.
  final bool endsAtStored;
}

typedef ChunkOpen = OpenedChunk<UpstreamBody>;

/// The range starts at or after the end of the body.
class ChunkPastEnd extends ChunkResult {
  const ChunkPastEnd(this.total);

  final int total;
}
