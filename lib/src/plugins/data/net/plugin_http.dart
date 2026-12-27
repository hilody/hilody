import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../../../foundation/result.dart';
import '../../../foundation/async/cancel_token.dart';
import '../../domain/net/address_class.dart';
import '../../domain/net/fetch_failure.dart';
import '../../domain/net/plugin_fetch_rules.dart';
import 'capped_body.dart';
import 'fetcher.dart' show defaultUserAgent;
import 'pinned_http.dart';
import 'tls_roots.dart';

/// One request of a plugin, already judged by the fetch rules.
class PluginHttpRequest {
  const PluginHttpRequest({
    required this.method,
    required this.url,
    required this.headers,
    required this.body,
  });

  /// `GET` or `POST`.
  final String method;
  final Uri url;

  /// Lower-case names, already filtered by `pluginRequestHeaders`.
  final Map<String, String> headers;
  final Uint8List body;
}

/// What came back; a redirect is an answer like any other.
class PluginHttpResponse {
  const PluginHttpResponse({
    required this.status,
    required this.headers,
    required this.body,
  });

  final int status;

  /// Lower-case names, one pair per value.
  final List<(String, String)> headers;
  final Uint8List body;
}

/// Why no answer came back. Carries no URL, header or body.
enum PluginHttpFailure {
  /// Socket, lookup or protocol failure.
  network,

  /// The secure connection was refused: certificate, host name or TLS
  /// protocol. The network itself works. Scripts see it as [network].
  tls,

  /// The network cannot be reached at all: the name lookup failed, or every
  /// address answered no route / network down. Scripts see it as [network].
  unreachable,

  /// The overall time passed after a socket was connected (head or body).
  timeout,

  /// No socket connected in time: lookup, dial or TLS handshake.
  connectTimeout,

  /// The name resolved to an address a plugin may not reach.
  blockedAddress,

  /// The body is over [pluginMaxResponseBytes].
  tooLarge,

  /// The caller cancelled.
  cancelled,
}

/// Exactly one HTTP exchange for a plugin, on the pinned transport.
///
/// Every request builds a new `HttpClient` that never uses a proxy; the host
/// is resolved once and any address of that answer may be reached, except that
/// plain `http` goes only to the user's own machine or network
/// ([AddressClass.local]); TLS checks the original name and no bad-certificate
/// callback exists. Redirects are not followed and connections are not reused. The
/// whole exchange is bounded by the deadline given to [send]; a timeout or a
/// cancel destroys the sockets. Nothing is thrown.
class PluginHttpClient {
  PluginHttpClient({
    this._resolver = systemHostResolver,
    this._dialer = systemSocketDialer,
    SecurityContext? context,
    this._connectLimit = pluginConnectTimeout,
  }) : _context = context ?? pluginTlsContext;

  final HostResolver _resolver;
  final SocketDialer _dialer;
  final SecurityContext? _context;
  final Duration _connectLimit;

  /// Sends [request]; ends within [deadline] (the connect step is bounded by
  /// the connect limit as well). A script `user-agent` replaces
  /// [defaultUserAgent], which is sent only when the script set none.
  /// [onSending] fires once immediately before the first dial begins (the TLS
  /// handshake already names the host), never when the lookup or dial budget
  /// expires before dialing.
  Future<Result<PluginHttpResponse, PluginHttpFailure>> send(
    PluginHttpRequest request, {
    required Duration deadline,
    CancelToken? cancel,
    void Function()? onSending,
  }) {
    final session = newSession(request, onSending: onSending);

    final result = Completer<Result<PluginHttpResponse, PluginHttpFailure>>();
    void stop() => session.stop();

    void abort(PluginHttpFailure why) {
      if (result.isCompleted) return;
      // Complete first: stopping fails the work in flight, and that failure
      // must not replace the real reason.
      result.complete(Err(why));
      stop();
    }

    final timer = Timer(deadline, () => abort(session.timeoutKind));
    final unlisten = cancel?.listen(() => abort(PluginHttpFailure.cancelled));
    if (!result.isCompleted) {
      _exchange(session, request).then(
        (ok) {
          if (!result.isCompleted) result.complete(Ok(ok));
        },
        onError: (Object e) {
          if (!result.isCompleted) result.complete(Err(pluginHttpFailureOf(e)));
        },
      );
    }
    return result.future.whenComplete(() {
      timer.cancel();
      unlisten?.call();
      stop();
    });
  }

  /// One new transport for one exchange: its own `HttpClient`, no proxy, the
  /// pinned connection rules. Shared by [send] and the stream reader so both
  /// obey the same rules. The caller must [PluginHttpSession.stop] it.
  /// [onSending] fires once immediately before the first dial begins.
  PluginHttpSession newSession(
    PluginHttpRequest request, {
    void Function()? onSending,
  }) {
    final client = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..userAgent = request.headers['user-agent'] ?? defaultUserAgent;
    final session = PluginHttpSession._(client);
    final pinned = pinnedConnectionFactory(
      check: (url, addresses) {
        if (session.stopped) {
          throw const FetchFailure(FetchFailureKind.cancelled);
        }
        // Refused here only when no address of the answer may carry `http`:
        // the dialer skips the others one by one, so a home server that is
        // off stays a network failure.
        if (url.isScheme('http') && !addresses.any(_isLocal)) {
          throw const _BlockedAddress();
        }
      },
      resolver: _resolver,
      dialer: (address, port) {
        if (session.stopped) {
          throw const FetchFailure(FetchFailureKind.cancelled);
        }
        if (request.url.isScheme('http') && !_isLocal(address)) {
          throw const SkippedAddress();
        }
        if (!session.dialing) {
          session.dialing = true;
          onSending?.call();
        }
        return _dialer(address, port);
      },
      context: _context,
      connectTimeout: _connectLimit,
    );
    // `HttpClient.close(force)` cannot cancel a dial it does not track yet: a
    // socket that connects after a stop is destroyed here and never used.
    client.connectionFactory = (url, proxyHost, proxyPort) async {
      final task = await pinned(url, proxyHost, proxyPort);
      void refuse() => throw const FetchFailure(FetchFailureKind.cancelled);
      if (session.stopped) {
        task.cancel();
        unawaited(task.socket.then((s) => s.destroy(), onError: (_) {}));
        refuse();
      }
      return ConnectionTask.fromSocket(
        task.socket.then((socket) {
          session.connected = true;
          if (session.stopped) {
            socket.destroy();
            refuse();
          }
          return socket;
        }),
        task.cancel,
      );
    };
    return session;
  }

  Future<PluginHttpResponse> _exchange(
    PluginHttpSession session,
    PluginHttpRequest request,
  ) async {
    final response = await session.start(request);
    final body = await readCappedBody(
      response,
      pluginMaxResponseBytes,
      ensureActive: session.ensureActive,
    );
    return PluginHttpResponse(
      status: response.statusCode,
      headers: pluginResponseHeaders(response),
      body: body,
    );
  }
}

/// The header pairs of [response], lower-case names, one pair per value.
List<(String, String)> pluginResponseHeaders(HttpClientResponse response) {
  final headers = <(String, String)>[];
  response.headers.forEach((name, values) {
    for (final value in values) {
      headers.add((name.toLowerCase(), value));
    }
  });
  return headers;
}

/// One exchange on its own transport (see [PluginHttpClient.newSession]).
class PluginHttpSession {
  PluginHttpSession._(this._client);

  final HttpClient _client;

  /// Set by [stop]; a dial that finishes after it is destroyed.
  bool stopped = false;

  /// Set once a socket connected (TCP and TLS done); read when a deadline
  /// fires to tell a connect timeout from a head timeout.
  bool connected = false;

  /// Set when the first dial begins, so the send callback fires once.
  bool dialing = false;

  /// The failure for a deadline that fires now.
  PluginHttpFailure get timeoutKind =>
      connected ? PluginHttpFailure.timeout : PluginHttpFailure.connectTimeout;

  /// Destroys every socket of the session. Safe to call again.
  void stop() {
    stopped = true;
    try {
      _client.close(force: true);
    } on Object {
      // Closing a client that already failed is not an error to report.
    }
  }

  /// Throws a `cancelled` failure once the session was stopped.
  void ensureActive() {
    if (stopped) throw const FetchFailure(FetchFailureKind.cancelled);
  }

  /// Sends [request] and returns once the response head is in; redirects are
  /// not followed and the connection is not kept alive.
  Future<HttpClientResponse> start(PluginHttpRequest request) async {
    final call = await _client.openUrl(request.method, request.url);
    ensureActive();
    call
      ..followRedirects = false
      ..persistentConnection = false;
    for (final MapEntry(key: name, value: value) in request.headers.entries) {
      // Set through `HttpClient.userAgent`.
      if (name == 'user-agent') continue;
      call.headers.set(name, value);
    }
    if (request.method == 'POST') {
      call.contentLength = request.body.length;
    }
    if (request.method == 'POST' && request.body.isNotEmpty) {
      call.add(request.body);
    }
    final response = await call.close();
    ensureActive();
    return response;
  }
}

bool _isLocal(InternetAddress address) =>
    classifyAddress(address.rawAddress) == AddressClass.local;

/// The name resolved to an address a plugin may not reach.
class _BlockedAddress implements Exception {
  const _BlockedAddress();

  @override
  String toString() => 'BlockedAddress';
}

/// Maps anything an exchange threw to a failure that carries no text.
PluginHttpFailure pluginHttpFailureOf(Object error) {
  if (error is _BlockedAddress) return PluginHttpFailure.blockedAddress;
  if (error is FetchFailure) {
    return switch (error.kind) {
      FetchFailureKind.tooLarge => PluginHttpFailure.tooLarge,
      FetchFailureKind.cancelled => PluginHttpFailure.cancelled,
      _ => PluginHttpFailure.network,
    };
  }
  if (error is NetworkUnreachable) return PluginHttpFailure.unreachable;
  if (error is ConnectTimeout) return PluginHttpFailure.connectTimeout;
  if (error is TimeoutException) return PluginHttpFailure.timeout;
  // A connection dropped mid-handshake is a `HandshakeException` too, but
  // carries no TLS error: that one stays `network`.
  if (error is CertificateException ||
      (error is TlsException && error.osError != null)) {
    return PluginHttpFailure.tls;
  }
  // Socket, HTTP, closed client and anything else: the text of the
  // original may name the address, so it is dropped.
  return PluginHttpFailure.network;
}
