import 'dart:async';
import 'dart:collection';
import 'dart:io' show HttpDate, HttpException;
import 'dart:typed_data';

import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart' show SourceRetryAfter;
import 'package:logging/logging.dart';

import '../../../../playback/data/remote_open_coordinator.dart' show OpenClock;
import '../../../../playback/data/stream_proxy/proxy_limits.dart';
import '../../../../playback/data/stream_proxy/proxy_refusal.dart';
import '../../../../playback/data/stream_proxy/upstream_opener.dart';
import '../../../../playback/domain/playback_notice.dart';
import '../../../../playback/domain/remote_origin.dart';
import '../../../../playback/domain/remote_playback.dart';

final _log = Logger('cloud.opener');
final _contentRange = RegExp(r'^bytes\s+(\d{1,15})-(\d{1,15})/(\d{1,15}|\*)$');
final _unsatisfied = RegExp(r'^bytes\s+\*/(\d{1,15})$');
const _bufferPauseBytes = 1024 * 1024;
const _defaultRateLimitWait = Duration(minutes: 1);

/// Maps a cloud [SourceError] to the playback failure class.
///
/// 401/403 triggers [onAuthFailed] so the account transitions to `needsLogin`
/// and playback pauses with a settings notice. 404 is a track-level `gone`
/// failure. Offline / unreachable / timeout distinguish device offline from
/// server trouble so `startLost` and source-level notices behave like online.
RemoteFailure? failureOfCloudError(
  SourceError error, {
  required CloudOrigin origin,
  required String sourceName,
  required DateTime now,
  required void Function(String uid) onAuthFailed,
  void Function()? onTrackGone,
  bool Function()? isOffline,
}) {
  final offline = isOffline?.call() ?? false;
  switch (error.kind) {
    case SourceErrorKind.cancelled:
      return null;
    case SourceErrorKind.authFailed:
    case SourceErrorKind.authUnsupported:
      onAuthFailed(origin.sourceUid);
      return RemoteFailure(
        RemoteFailureKind.authRequired,
        origin: origin,
        sourceName: sourceName,
        code: error.statusCode == null ? null : codeHttp(error.statusCode!),
      );
    case SourceErrorKind.notFound:
      if (error.trackGone) onTrackGone?.call();
      return RemoteFailure(
        RemoteFailureKind.track,
        origin: origin,
        sourceName: sourceName,
        cause: RemoteFailureCause.gone,
        code: 'gone',
      );
    case SourceErrorKind.rateLimited:
      final wait = error.retryAfter ?? _defaultRateLimitWait;
      return RemoteFailure(
        RemoteFailureKind.rateLimited,
        origin: origin,
        sourceName: sourceName,
        until: now.add(wait),
        pauseLength: wait,
        code: error.statusCode == null ? null : codeHttp(error.statusCode!),
      );
    case SourceErrorKind.offline:
      return RemoteFailure(
        RemoteFailureKind.offline,
        origin: origin,
        sourceName: sourceName,
        code: codeUnreachable,
      );
    case SourceErrorKind.unreachable:
    case SourceErrorKind.timeout:
      if (offline) {
        return RemoteFailure(
          RemoteFailureKind.offline,
          origin: origin,
          sourceName: sourceName,
          code: codeUnreachable,
        );
      }
      return RemoteFailure(
        RemoteFailureKind.busy,
        origin: origin,
        sourceName: sourceName,
        code: codeTimeout,
      );
    case SourceErrorKind.protocol:
    case SourceErrorKind.notThisProtocol:
      final status = error.statusCode;
      if (status != null && status >= 500) {
        return RemoteFailure(
          RemoteFailureKind.busy,
          origin: origin,
          sourceName: sourceName,
          code: codeTimeout,
        );
      }
      return failureOfRefusal(
        ProxyRefusal.badAnswer,
        origin: origin,
        sourceName: sourceName,
      );
  }
}

/// Opens playback byte ranges from a cloud [StorageProvider] at
/// [SourcePriority.playback], bypassing the scan queue on the host limiter.
class CloudUpstreamOpener implements UpstreamOpener {
  CloudUpstreamOpener({
    required this.provider,
    required this.locator,
    required this.origin,
    required this.sourceName,
    required this.limits,
    required this.clock,
    required this.onAuthFailed,
    this.onTrackGone,
    this.onReachable,
    this.knownSize,
    this.isOffline,
    this.priority = SourcePriority.playback,
  });

  final StorageProvider provider;
  final String locator;
  final CloudOrigin origin;
  final String sourceName;
  final ProxyLimits limits;
  final OpenClock clock;
  final void Function(String uid) onAuthFailed;
  final void Function()? onTrackGone;

  /// The source answered with bytes of the file.
  final void Function(String uid)? onReachable;
  final int? knownSize;
  final bool Function()? isOffline;

  /// Below [SourcePriority.playback] for work nobody waits for.
  final SourcePriority priority;

  RemoteFailure _refusal(ProxyRefusal why) =>
      failureOfRefusal(why, origin: origin, sourceName: sourceName);

  RemoteFailure? _mapError(SourceError error) => failureOfCloudError(
    error,
    origin: origin,
    sourceName: sourceName,
    now: clock.now(),
    onAuthFailed: onAuthFailed,
    onTrackGone: onTrackGone,
    isOffline: isOffline,
  );

  @override
  Future<BodyResult<ChunkResult>> open(
    UpstreamTarget target,
    int start,
    int? end, {
    required CancelToken cancel,
    required Duration deadline,
    bool Function()? takeRequest,
  }) async {
    if (start < 0 || (end != null && end < start)) {
      return Err(_refusal(ProxyRefusal.badAnswer));
    }
    if (cancel.isCancelled) return const Err(null);
    if (takeRequest != null && !takeRequest()) {
      return Err(_refusal(ProxyRefusal.badAnswer));
    }
    final cap = deadline < limits.chunkHeadDeadline
        ? deadline
        : limits.chunkHeadDeadline;
    if (cap <= Duration.zero) {
      return Err(_mapError(const SourceError(SourceErrorKind.timeout)));
    }

    final reqCancel = CancelToken();
    final aborted = Completer<Result<SourceStreamResponse, SourceError>>();
    var timedOut = false;
    final unlink = cancel.listen(() {
      reqCancel.cancel();
      if (!aborted.isCompleted) {
        aborted.complete(const Err(SourceError(SourceErrorKind.cancelled)));
      }
    });
    final timer = clock.timer(cap, () {
      timedOut = true;
      reqCancel.cancel();
      if (!aborted.isCompleted) {
        aborted.complete(const Err(SourceError(SourceErrorKind.timeout)));
      }
    });

    final Future<Result<SourceStreamResponse, SourceError>> pending;
    try {
      pending = provider.openRange(
        locator,
        start: start,
        endInclusive: end,
        priority: priority,
        cancel: reqCancel,
      );
    } on SourceError catch (e) {
      timer.cancel();
      unlink();
      if (cancel.isCancelled) return const Err(null);
      return Err(
        _mapError(timedOut ? const SourceError(SourceErrorKind.timeout) : e),
      );
    } on Object {
      timer.cancel();
      unlink();
      if (cancel.isCancelled) return const Err(null);
      return Err(
        _mapError(
          timedOut
              ? const SourceError(SourceErrorKind.timeout)
              : const SourceError(SourceErrorKind.unreachable),
        ),
      );
    }

    var settledByAbort = false;
    final Result<SourceStreamResponse, SourceError> result;
    try {
      result = await Future.any([
        pending,
        aborted.future.then((early) {
          settledByAbort = true;
          return early;
        }),
      ]);
    } on SourceError catch (e) {
      timer.cancel();
      unlink();
      if (cancel.isCancelled) return const Err(null);
      return Err(
        _mapError(timedOut ? const SourceError(SourceErrorKind.timeout) : e),
      );
    } on Object {
      timer.cancel();
      unlink();
      if (cancel.isCancelled) return const Err(null);
      return Err(
        _mapError(
          timedOut
              ? const SourceError(SourceErrorKind.timeout)
              : const SourceError(SourceErrorKind.unreachable),
        ),
      );
    }
    timer.cancel();
    unlink();

    if (settledByAbort) {
      unawaited(
        pending.then((late) {
          if (late case Ok(:final value)) _closeQuietly(value);
        }, onError: (Object _) {}),
      );
    }

    if (cancel.isCancelled) {
      if (result case Ok(:final value)) _closeQuietly(value);
      return const Err(null);
    }
    if (timedOut) {
      if (result case Ok(:final value)) _closeQuietly(value);
      return Err(_mapError(const SourceError(SourceErrorKind.timeout)));
    }

    switch (result) {
      case Err(:final error):
        return Err(_mapError(error));
      case Ok(:final value):
        final accepted = _acceptResponse(value, target, start, end, cancel);
        if (accepted case Ok(value: ChunkOpen())) {
          onReachable?.call(origin.sourceUid);
        }
        return accepted;
    }
  }

  BodyResult<ChunkResult> _acceptResponse(
    SourceStreamResponse response,
    UpstreamTarget target,
    int start,
    int? end,
    CancelToken cancel,
  ) {
    final encoding = response.headers['content-encoding']?.trim().toLowerCase();
    if (encoding != null && encoding.isNotEmpty && encoding != 'identity') {
      response.close();
      return Err(_refusal(ProxyRefusal.badAnswer));
    }
    if (response.status == 206) {
      final span = _validRange(response.headers, start, end, limits);
      if (span == null) {
        response.close();
        return Err(_refusal(ProxyRefusal.badAnswer));
      }
      final body = _CloudBody(
        response,
        totalLength: span.total,
        rangeHonoured: true,
        clock: clock,
        cancel: cancel,
        mapError: _mapError,
      );
      return Ok(
        ChunkOpen(
          body,
          span.start,
          span.end,
          span.total,
          target,
          etag: _version(response),
        ),
      );
    }
    if (response.status == 200) {
      final headerLen = int.tryParse(
        response.headers['content-length']?.trim() ?? '',
      );
      final total = (headerLen != null && headerLen > 0)
          ? headerLen
          : (knownSize != null && knownSize! > 0 ? knownSize : null);
      if (total == null) {
        response.close();
        return Err(_refusal(ProxyRefusal.badAnswer));
      }
      if (start >= total) {
        response.close();
        return Ok(ChunkPastEnd(total));
      }
      final body = _CloudBody(
        response,
        totalLength: total,
        rangeHonoured: false,
        clock: clock,
        cancel: cancel,
        mapError: _mapError,
      );
      return Ok(
        ChunkOpen(
          body,
          start,
          total - 1,
          total,
          target,
          etag: _version(response),
        ),
      );
    }
    final rangeHeader = response.headers['content-range'];
    final retryHeader = response.headers['retry-after'];
    response.close();
    if (response.status == 416) {
      final size =
          _unsatisfiedTotal(rangeHeader) ??
          parseContentRange(rangeHeader)?.total;
      return size == null || size > start
          ? Err(_refusal(ProxyRefusal.badAnswer))
          : Ok(ChunkPastEnd(size));
    }
    return Err(
      _mapError(
        SourceError.fromStatus(
          response.status,
          retryAfter: SourceRetryAfter.parse(retryHeader, clock.now()),
        ),
      ),
    );
  }
}

/// What tells this file from another of the same size. A server without an
/// `ETag` (Navidrome) may still date the file.
String? _version(SourceStreamResponse response) {
  final headers = response.headers;
  if (headers['etag'] case final etag?) return etag;
  final modified = headers['last-modified'];
  final changed = _date(modified), sent = _date(headers['date']);
  // A date made up while answering would name another file every time.
  if (changed == null || sent == null) return null;
  return sent.difference(changed) < const Duration(minutes: 1)
      ? null
      : modified;
}

DateTime? _date(String? value) {
  if (value == null) return null;
  try {
    return HttpDate.parse(value);
  } on HttpException {
    return null;
  } on FormatException {
    return null;
  }
}

({int start, int end, int? total})? parseContentRange(String? value) {
  if (value == null) return null;
  final match = _contentRange.firstMatch(value.trim());
  if (match == null) return null;
  final start = int.parse(match.group(1)!);
  final end = int.parse(match.group(2)!);
  final total = int.tryParse(match.group(3)!);
  if (end < start || (total != null && end >= total)) return null;
  return (start: start, end: end, total: total);
}

int? _unsatisfiedTotal(String? value) {
  if (value == null) return null;
  final match = _unsatisfied.firstMatch(value.trim());
  return match == null ? null : int.parse(match.group(1)!);
}

({int start, int end, int total})? _validRange(
  Map<String, String> headers,
  int from,
  int? to,
  ProxyLimits limits,
) {
  final parsed = parseContentRange(headers['content-range']);
  final total = parsed?.total;
  if (parsed == null || total == null) return null;
  final length = int.tryParse(headers['content-length']?.trim() ?? '');
  if (length != null && length != parsed.end - parsed.start + 1) return null;
  if (parsed.start != from) return null;
  if (to != null && parsed.end > to) return null;
  if (parsed.end != total - 1) {
    final requested = to == null ? total - from : to - from + 1;
    var least = limits.minChunkProgress;
    if (requested < least) least = requested;
    if (total - from < least) least = total - from;
    if (parsed.end + 1 - from < least) return null;
  }
  return (start: parsed.start, end: parsed.end, total: total);
}

void _closeQuietly(SourceStreamResponse response) {
  try {
    response.close();
  } on Object catch (e) {
    _log.fine('cloud open close failed (${e.runtimeType})');
  }
}

class _CloudBody implements UpstreamBody {
  _CloudBody(
    this._response, {
    required this.totalLength,
    required this.rangeHonoured,
    required this.clock,
    required CancelToken cancel,
    required this.mapError,
  }) {
    _unlisten = cancel.listen(() => unawaited(close()));
    _sub = _response.body.listen(
      _onData,
      onError: _onError,
      onDone: _onDone,
      cancelOnError: true,
    );
  }

  final SourceStreamResponse _response;
  final OpenClock clock;
  final RemoteFailure? Function(SourceError error) mapError;

  @override
  final int totalLength;
  @override
  int get status => _response.status;
  @override
  final bool rangeHonoured;

  late final StreamSubscription<List<int>> _sub;
  late final void Function() _unlisten;
  final _chunks = Queue<Uint8List>();
  int _offset = 0;
  int _buffered = 0;
  bool _paused = false;
  bool _ended = false;
  bool _closed = false;
  bool _released = false;
  bool _failed = false;
  RemoteFailure? _failure;
  Completer<BodyResult<UpstreamRead>>? _pending;
  int _pendingMax = 0;
  Timer? _idleTimer;

  @override
  Future<BodyResult<UpstreamRead>> read({
    required int maxBytes,
    required Duration wait,
  }) {
    if (_pending != null) {
      return Future.value(
        Err(mapError(const SourceError(SourceErrorKind.protocol))),
      );
    }
    final limit = maxBytes < 1 ? 1 : maxBytes;
    if (_buffered > 0) return Future.value(Ok(_take(limit)));
    if (_failed) return Future.value(Err(_failure));
    if (_ended) {
      return Future.value(Ok((bytes: Uint8List(0), isIdle: false, done: true)));
    }
    if (_closed) return Future.value(const Err(null));
    if (wait <= Duration.zero) {
      return Future.value(Ok((bytes: Uint8List(0), isIdle: true, done: false)));
    }
    final pending = _pending = Completer<BodyResult<UpstreamRead>>();
    _pendingMax = limit;
    _idleTimer = clock.timer(wait, () {
      _idleTimer = null;
      _pending = null;
      if (!pending.isCompleted) {
        pending.complete(Ok((bytes: Uint8List(0), isIdle: true, done: false)));
      }
    });
    return pending.future;
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _chunks.clear();
    _buffered = 0;
    _offset = 0;
    _release();
    final pending = _pending;
    _pending = null;
    if (pending != null && !pending.isCompleted) {
      pending.complete(const Err(null));
    }
  }

  void _onData(List<int> data) {
    if (_closed || data.isEmpty) return;
    _chunks.add(data is Uint8List ? data : Uint8List.fromList(data));
    _buffered += data.length;
    if (_buffered >= _bufferPauseBytes && !_paused) {
      _paused = true;
      _sub.pause();
    }
    _settle();
  }

  void _onError(Object error) {
    if (_closed) return;
    final sourceError = switch (error) {
      SourceError() => error,
      SourceNetError() => SourceError.fromNetwork(error),
      _ => const SourceError(SourceErrorKind.unreachable),
    };
    _failed = true;
    _failure = mapError(sourceError);
    _release();
    _settle();
  }

  void _onDone() {
    if (_closed) return;
    _ended = true;
    _release();
    _settle();
  }

  void _release() {
    if (_released) return;
    _released = true;
    _idleTimer?.cancel();
    _idleTimer = null;
    _unlisten();
    unawaited(
      _sub.cancel().then(
        (_) {},
        onError: (Object e) =>
            _log.fine('cloud body cancel failed (${e.runtimeType})'),
      ),
    );
    try {
      _response.close();
    } on Object catch (e) {
      _log.fine('cloud body close failed (${e.runtimeType})');
    }
  }

  void _settle() {
    final pending = _pending;
    if (pending == null) return;
    final BodyResult<UpstreamRead> answer;
    if (_buffered > 0) {
      answer = Ok(_take(_pendingMax));
    } else if (_failed) {
      answer = Err(_failure);
    } else if (_ended) {
      answer = Ok((bytes: Uint8List(0), isIdle: false, done: true));
    } else {
      return;
    }
    _pending = null;
    _idleTimer?.cancel();
    _idleTimer = null;
    if (!pending.isCompleted) pending.complete(answer);
  }

  UpstreamRead _take(int max) {
    final out = BytesBuilder(copy: false);
    var left = max;
    while (left > 0 && _chunks.isNotEmpty) {
      final chunk = _chunks.first;
      final available = chunk.length - _offset;
      if (available <= left) {
        out.add(_offset == 0 ? chunk : Uint8List.sublistView(chunk, _offset));
        _chunks.removeFirst();
        _offset = 0;
        left -= available;
        _buffered -= available;
      } else {
        out.add(Uint8List.sublistView(chunk, _offset, _offset + left));
        _offset += left;
        _buffered -= left;
        left = 0;
      }
    }
    if (_paused && _buffered < _bufferPauseBytes) {
      _paused = false;
      if (!_closed && !_ended && !_failed) _sub.resume();
    }
    return (bytes: out.takeBytes(), isIdle: false, done: false);
  }
}
