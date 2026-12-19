import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:logging/logging.dart';

import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/result.dart';
import '../../domain/net/source_address.dart';
import '../../domain/net/source_http_types.dart';
import '../../domain/net/source_net_error.dart';
import '../../domain/net/source_priority.dart';
import 'host_limiter.dart';
import 'source_call.dart';
import 'source_exchange.dart';
import 'source_net_mapping.dart';

final _log = Logger('SourceHttp');

const _maxRedirects = 5;

/// How `HttpClient` opens a socket; tests replace it to stage a connect that
/// never finishes.
typedef ConnectionFactory = Future<ConnectionTask<Socket>> Function(
  Uri url,
  String? proxyHost,
  int? proxyPort,
);

/// The HTTP client of one user-added source account (a Subsonic, WebDAV or
/// other server of their own).
///
/// Every instance owns one `HttpClient` and accepts every TLS certificate on
/// it (self-signed, wrong name, expired): a home server rarely has a public
/// one, and the account is the user's own choice. That trust lives on this
/// client only. Nothing here touches `HttpOverrides`, and plugins and every
/// other client keep the normal checks. https still encrypts the traffic; it
/// no longer proves who is at the other end.
///
/// The caller adds authentication headers. Redirects are followed by hand
/// within the same origin (same scheme, host and effective port) or on an
/// `http` to `https` upgrade for the same host when the port stays the same or
/// changes from default 80 to default 443; any other target ends in
/// `redirectRefused` and credentials or bodies go nowhere else.
/// Nothing here writes a URL, host, path, query or header into an error or
/// a log.
class SourceHttpClient {
  SourceHttpClient({
    this._limiter,
    this._isOffline,
    this._connectTimeout = const Duration(seconds: 10),
    Duration idleTimeout = const Duration(seconds: 30),
    this.retryDelay = const Duration(seconds: 1),
    this.defaultDeadline = const Duration(seconds: 30),
    this.maxApiBytes = sourceMaxApiBytes,
  }) : _http = HttpClient()
         ..idleTimeout = idleTimeout
         ..autoUncompress = true
         ..findProxy = ((_) => 'DIRECT')
         ..userAgent = 'Hilody'
         // The one place a certificate is accepted whatever it says.
         ..badCertificateCallback = ((_, _, _) => true);

  final HttpClient _http;

  /// Replaces how sockets are opened. With a factory set, TLS is the
  /// factory's job, so production code never sets it.
  @visibleForTesting
  set connectionFactory(ConnectionFactory? factory) =>
      _http.connectionFactory = factory;

  /// Own connect limit: `HttpClient.connectionTimeout` throws a plain
  /// `SocketException` that cannot be told from a dropped connection.
  final Duration _connectTimeout;
  final HostLimiter? _limiter;
  final bool Function()? _isOffline;

  /// Wait before the single retry of a request whose connection dropped.
  final Duration retryDelay;

  /// Time allowed for one request (answer head and body) when the caller
  /// names none.
  final Duration defaultDeadline;

  /// Largest body [send] reads into memory when the call names no limit.
  final int maxApiBytes;

  /// Remaining rate-limit pause and HTTP status for [url]'s host, or null
  /// when no 429/503 pause is active or no limiter is attached.
  ({Duration remaining, int? statusCode})? rateLimitOf(Uri url) =>
      _limiter?.rateLimitOf(sourceHostKey(url));

  /// Registers [onRateLimited] to fire when a 429 or 503 pause starts or
  /// extends on [url]'s host. Returns an unsubscribe callback.
  void Function() listenRateLimit(Uri url, void Function() onRateLimited) =>
      _limiter?.listenRateLimit(sourceHostKey(url), onRateLimited) ?? () {};

  final _closing = CancelToken();
  bool _closed = false;

  /// Sends [request] and reads the whole answer (at most [maxBytes], default
  /// 32 MiB), for JSON and XML. Never throws.
  ///
  /// When [deadlineIncludesQueue] is true, [deadline] starts before waiting
  /// for a host slot or backoff even for [SourcePriority.scan] requests;
  /// ordinary background scans keep waiting for a slot first.
  Future<Result<SourceResponse, SourceNetError>> send(
    SourceRequest request, {
    CancelToken? cancel,
    Duration? deadline,
    int? maxBytes,
    bool deadlineIncludesQueue = false,
  }) =>
      _run(
        request,
        cancel,
        deadline,
        stream: false,
        maxBytes: maxBytes ?? maxApiBytes,
        deadlineIncludesQueue: deadlineIncludesQueue,
      ).then(
        (result) => switch (result) {
          Ok(:final value) => Ok(value as SourceResponse),
          Err(:final error) => Err(error),
        },
      );

  /// Sends [request] (any method, with or without a body) and hands over the
  /// body as a stream, with no size limit, for answers parsed as they
  /// arrive (a WebDAV listing). [deadline] covers the answer head only. The
  /// returned stream must be listened to or closed. Never throws.
  Future<Result<SourceStreamResponse, SourceNetError>> openStream(
    SourceRequest request, {
    CancelToken? cancel,
    Duration? deadline,
  }) => _openStream(request, cancel, deadline, identity: false);

  /// Like [openStream] for audio ranges (`Range` header from the caller):
  /// asks for no compression, since byte offsets of an encoded body cannot
  /// be decoded part by part.
  Future<Result<SourceStreamResponse, SourceNetError>> openRange(
    SourceRequest request, {
    CancelToken? cancel,
    Duration? deadline,
  }) => _openStream(request, cancel, deadline, identity: true);

  Future<Result<SourceStreamResponse, SourceNetError>> _openStream(
    SourceRequest request,
    CancelToken? cancel,
    Duration? deadline, {
    required bool identity,
  }) =>
      _run(
        request,
        cancel,
        deadline,
        stream: true,
        identity: identity,
        maxBytes: 0,
      ).then(
        (result) => switch (result) {
          Ok(:final value) => Ok(value as SourceStreamResponse),
          Err(:final error) => Err(error),
        },
      );

  /// Closes the connections. Requests in flight fail.
  void close() {
    if (_closed) return;
    _closed = true;
    _closing.cancel();
    _http.close(force: true);
  }

  Future<Result<Object, SourceNetError>> _run(
    SourceRequest request,
    CancelToken? cancel,
    Duration? deadline, {
    required bool stream,
    required int maxBytes,
    bool identity = false,
    bool deadlineIncludesQueue = false,
  }) {
    final result = Completer<Result<Object, SourceNetError>>();
    final call = SourceCall();
    // Cancelled when the call stops, so a request still queued for a host
    // slot leaves the queue and takes no slot.
    final slotWait = CancelToken();

    HostPermit? permit;
    var handedOver = false;
    // The request reached the host (a slot was held and it was opened).
    var sent = false;
    var timeoutReported = false;
    void reportTimeoutOnce() {
      if (timeoutReported || !sent) return;
      if (_isOffline?.call() ?? false) return;
      timeoutReported = true;
      permit?.reportTimeout();
    }

    void fail(SourceNetErrorKind kind) {
      call.stop(kind);
      slotWait.cancel();
      if (call.reason == SourceNetErrorKind.timeout) reportTimeoutOnce();
      if (!result.isCompleted) result.complete(Err(SourceNetError(kind)));
    }

    final hostKey = sourceHostKey(request.url);
    final effectiveDeadline = deadline ?? defaultDeadline;
    final unlisten = cancel?.listen(() => fail(SourceNetErrorKind.cancelled));
    Timer? timer;
    // The timeout is reported to the limiter once: immediately when a sent
    // request hits its deadline, or below when a connect timeout surfaces.
    void startDeadline() {
      timer = Timer(effectiveDeadline, () {
        if (!sent && request.priority != SourcePriority.playback) {
          final rl = _limiter?.rateLimitOf(hostKey);
          if (rl != null) {
            call.stop(SourceNetErrorKind.rateLimited);
            slotWait.cancel();
            if (!result.isCompleted) {
              result.complete(
                Err(
                  SourceNetError(
                    SourceNetErrorKind.rateLimited,
                    statusCode: rl.statusCode,
                    retryAfter: rl.remaining,
                  ),
                ),
              );
            }
            return;
          }
        }
        fail(SourceNetErrorKind.timeout);
      });
    }

    // Ordinary scans wait for a slot (or out a backoff) as long as it takes:
    // their deadline starts once the slot is theirs. Other requests, and scans
    // that opt into [deadlineIncludesQueue], count the wait.
    final deadlineAfterSlot =
        !deadlineIncludesQueue && request.priority == SourcePriority.scan;
    if (!deadlineAfterSlot) startDeadline();

    Future<void> work() async {
      if (_closed) throw const SourceNetError(SourceNetErrorKind.cancelled);
      final limiter = _limiter;
      if (limiter != null) {
        if (!deadlineAfterSlot && request.priority != SourcePriority.playback) {
          final rl = limiter.rateLimitOf(hostKey);
          if (rl != null && rl.remaining > effectiveDeadline) {
            throw SourceNetError(
              SourceNetErrorKind.rateLimited,
              statusCode: rl.statusCode,
              retryAfter: rl.remaining,
            );
          }
        }
        final detach = _closing.listen(slotWait.cancel);
        try {
          permit = await limiter.acquire(
            hostKey,
            request.priority,
            cancel: slotWait,
          );
        } finally {
          detach();
        }
        // Close can race the grant before this continuation resumes.
        if (_closed) throw const SourceNetError(SourceNetErrorKind.cancelled);
      }
      call.check();
      if (deadlineAfterSlot) startDeadline();
      sent = true;
      final response = await _openHead(request, call, permit, identity);
      try {
        call.check();
      } on StoppedCall {
        unawaited(discard(response));
        rethrow;
      }
      if (stream) {
        permit?.reportSuccess();
        timer?.cancel();
        handedOver = true;
        final held = permit;
        final body = _BodyStream(response, call, held, unlisten);
        if (!result.isCompleted) {
          result.complete(
            Ok(
              SourceStreamResponse(
                status: response.statusCode,
                headers: flatHeaders(response.headers),
                body: body.stream,
                close: body.close,
              ),
            ),
          );
        } else {
          body.close();
        }
        return;
      }
      final bytes = await readLimited(response, call, maxBytes: maxBytes);
      call.check();
      permit?.reportSuccess();
      if (!result.isCompleted) {
        result.complete(
          Ok(
            SourceResponse(
              status: response.statusCode,
              headers: flatHeaders(response.headers),
              body: bytes,
            ),
          ),
        );
      }
    }

    work()
        .catchError((Object e) {
          final unexpected = e is Error && !_closed;
          var error = switch (e) {
            // Whatever `HttpClient.close` did to a request in flight.
            _ when _closed => const SourceNetError(
              SourceNetErrorKind.cancelled,
            ),
            StoppedCall(:final kind) => SourceNetError(kind),
            _ => sourceNetErrorOf(e, offline: _isOffline?.call() ?? false),
          };
          if (error.kind == SourceNetErrorKind.timeout) {
            if (_isOffline?.call() ?? false) {
              // The device is the problem, not the host.
              error = const SourceNetError(SourceNetErrorKind.offline);
            } else {
              reportTimeoutOnce();
            }
          }
          if (unexpected) {
            // A bug, not a network failure. The type only: the text can hold
            // a URL.
            _log.warning('request failed unexpectedly: ${e.runtimeType}');
          }
          _log.fine('request failed: ${error.kind.name}');
          if (!result.isCompleted) result.complete(Err(error));
        })
        .whenComplete(() {
          timer?.cancel();
          if (!handedOver) {
            unlisten?.call();
            permit?.release();
          }
        });
    return result.future;
  }

  /// Follows redirects by hand and returns the first answer that is not one.
  Future<HttpClientResponse> _openHead(
    SourceRequest request,
    SourceCall call,
    HostPermit? permit,
    bool identity,
  ) async {
    var url = request.url;
    var method = request.method;
    var body = request.body;
    var retried = false;
    for (var hops = 0; ; hops++) {
      HttpClientResponse response;
      while (true) {
        try {
          response = await _attempt(method, url, request, body, call, identity);
          break;
        } catch (e) {
          call.check();
          final retryable =
              !retried && method != 'POST' && isDroppedConnection(e);
          if (!retryable) rethrow;
          retried = true;
          await _pause(retryDelay, call);
        }
      }
      final status = response.statusCode;
      if (status == 429 || status == 503) {
        // The first of a repeated header; `value()` would throw here.
        final wait = SourceRetryAfter.parse(
          response.headers[HttpHeaders.retryAfterHeader]?.firstOrNull,
          DateTime.now(),
        );
        await discard(response);
        permit?.reportRateLimited(wait, statusCode: status);
        throw SourceNetError(
          SourceNetErrorKind.rateLimited,
          statusCode: status,
          retryAfter: wait,
        );
      }
      if (!followsRedirect(response)) return response;
      final locations = response.headers[HttpHeaders.locationHeader]!;
      await discard(response);
      if (locations.length > 1) {
        throw const SourceNetError(SourceNetErrorKind.protocol);
      }
      final location = locations.single;
      if (hops >= _maxRedirects) {
        throw const SourceNetError(SourceNetErrorKind.protocol);
      }
      final Uri next;
      try {
        next = url.resolve(location);
      } on FormatException {
        throw const SourceNetError(SourceNetErrorKind.protocol);
      }
      if (!isSafeRedirect(url, next)) {
        throw SourceNetError(
          SourceNetErrorKind.redirectRefused,
          statusCode: status,
        );
      }
      url = next;
      // 303, and 301/302 after a POST, turn into a plain GET.
      if (status == 303 ||
          ((status == 301 || status == 302) && method == 'POST')) {
        method = 'GET';
        body = null;
      }
    }
  }

  Future<HttpClientResponse> _attempt(
    String method,
    Uri url,
    SourceRequest request,
    List<int>? body,
    SourceCall call,
    bool identity,
  ) async {
    call.check();
    final http = await _open(method, url);
    call.onStop(http.abort);
    try {
      http.followRedirects = false;
      if (identity) {
        http.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      }
      request.headers.forEach(http.headers.set);
      if (body != null && body.isNotEmpty) {
        http.contentLength = body.length;
        http.add(body);
      }
      final response = await http.close();
      try {
        call.check();
      } on StoppedCall {
        unawaited(discard(response));
        rethrow;
      }
      return response;
    } finally {
      call.onStop(null);
    }
  }

  /// Opens the request, giving up after the connect limit. A connect that
  /// finishes after the limit is aborted.
  Future<HttpClientRequest> _open(String method, Uri url) {
    final opening = _http.openUrl(method, url);
    return opening.timeout(
      _connectTimeout,
      onTimeout: () {
        opening.then((request) => request.abort(), onError: (Object _) {});
        throw const SourceNetError(SourceNetErrorKind.timeout);
      },
    );
  }

  /// A wait the call's stop cuts short.
  Future<void> _pause(Duration delay, SourceCall call) {
    final done = Completer<void>();
    final timer = Timer(delay, () {
      if (!done.isCompleted) done.complete();
    });
    call.onStop(() {
      timer.cancel();
      if (!done.isCompleted) done.complete();
    });
    return done.future.whenComplete(() {
      call.onStop(null);
      call.check();
    });
  }
}

/// The body of a streamed answer: passes chunks on, and gives the slot back
/// when the body ends, fails, is cancelled or the call is cancelled.
class _BodyStream {
  _BodyStream(this._response, this._call, this._permit, this._unlisten) {
    _controller = StreamController<List<int>>(
      onListen: _start,
      onPause: () => _sub?.pause(),
      onResume: () => _sub?.resume(),
      onCancel: _finish,
    );
    _call.onStop(() {
      final kind = _call.reason!;
      _sub?.cancel();
      if (!_controller.isClosed) {
        _controller
          ..addError(SourceNetError(kind))
          ..close();
      }
      _finish();
    });
  }

  final HttpClientResponse _response;
  final SourceCall _call;
  final HostPermit? _permit;
  final void Function()? _unlisten;
  late final StreamController<List<int>> _controller;
  StreamSubscription<List<int>>? _sub;
  bool _finished = false;

  Stream<List<int>> get stream => _controller.stream;

  void _start() {
    _sub = _response.listen(
      _controller.add,
      onError: (Object e) {
        _controller.addError(sourceNetErrorOf(e));
      },
      onDone: () {
        _controller.close();
        _finish();
      },
    );
  }

  void close() {
    if (_sub == null) unawaited(discard(_response));
    _sub?.cancel();
    if (!_controller.isClosed) unawaited(_controller.close());
    _finish();
  }

  void _finish() {
    if (_finished) return;
    _finished = true;
    _sub?.cancel();
    _call.onStop(null);
    _unlisten?.call();
    _permit?.release();
  }
}
