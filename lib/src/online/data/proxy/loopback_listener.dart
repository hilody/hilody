import 'dart:async';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import 'proxy_limits.dart';
import 'proxy_paths.dart';
import 'proxy_precheck.dart';
import 'proxy_token.dart';

final _log = Logger('online.proxy');

/// Answers one request that passed [preCheck].
typedef ProxyRequestHandler = Future<Response> Function(
  Request request,
  ProxyTarget target,
);

/// Binds a server on [address] and [port].
typedef BindServer = Future<HttpServer> Function(
  InternetAddress address,
  int port,
);

Future<HttpServer> _bindPlain(InternetAddress address, int port) =>
    HttpServer.bind(address, port);

/// The `dart:io` server on `127.0.0.1` that mpv reads from.
///
/// Every request goes through [preCheck] before shelf sees it. At most
/// `limits.maxConnections` requests are served at once (dart:io counts a
/// request from its parse, so the current one is included); more are answered
/// `503` and closed. Idle sockets, even ones that never sent a byte, do not
/// count: they cannot starve a real request. An idle connection is closed
/// after `limits.serverIdle` (dart:io checks on that period, so within one to
/// two periods). When the
/// server dies it calls [onDown] (the owner ends every playthrough) and
/// binds again, on the last port first. Errors are logged by type only: a
/// message can name the request path, token included.
class LoopbackListener {
  LoopbackListener({
    required this.token,
    required this.limits,
    required this.handler,
    required this.onDown,
    this._bind = _bindPlain,
  });

  final ProxyToken token;
  final ProxyLimits limits;
  final ProxyRequestHandler handler;

  /// Called when the server died, before it is bound again.
  final void Function() onDown;
  final BindServer _bind;

  final _ready = Completer<void>();
  HttpServer? _server;
  Future<void>? _starting;
  int _lastPort = 0;
  var _closed = false;

  /// Completes once the first bind succeeded.
  Future<void> get ready => _ready.future;

  /// The last bound port, null before the first bind.
  int? get port => _lastPort == 0 ? null : _lastPort;

  bool get isUp => _server != null;

  /// Binds when not bound; calls in a row share one bind. A failed bind is
  /// not kept: the error is thrown and the next call tries again.
  Future<void> start() {
    if (_closed || _server != null) return Future.value();
    return _starting ??= _bindServer().whenComplete(() => _starting = null);
  }

  Future<void> close() async {
    _closed = true;
    final server = _server;
    _server = null;
    try {
      await _starting;
    } on Object {
      // The failed bind was reported to its caller.
    }
    await server?.close(force: true);
  }

  Future<void> _bindServer() async {
    final loopback = InternetAddress.loopbackIPv4;
    HttpServer server;
    try {
      server = await _bind(loopback, _lastPort);
    } on Object {
      // The last port is taken: any port will do.
      if (_lastPort == 0) rethrow;
      server = await _bind(loopback, 0);
    }
    if (_closed) {
      await server.close(force: true);
      return;
    }
    _server = server;
    _lastPort = server.port;
    server.idleTimeout = limits.serverIdle;
    server.listen(
      (request) => _onRequest(server, request),
      onError: _onServerError,
      onDone: () => _died(server),
    );
    if (!_ready.isCompleted) _ready.complete();
  }

  var _errors = 0;
  DateTime? _errorLoggedAt;

  /// Accept errors can come in floods: one warning a minute, with a count.
  void _onServerError(Object e) {
    _errors++;
    final now = DateTime.now();
    final last = _errorLoggedAt;
    if (last != null && now.difference(last) < const Duration(minutes: 1)) {
      return;
    }
    _errorLoggedAt = now;
    _log.warning('server error (${e.runtimeType}), $_errors so far');
  }

  void _died(HttpServer server) {
    if (_closed || !identical(_server, server)) return;
    _server = null;
    _log.warning('server down, rebinding');
    try {
      onDown();
    } on Object catch (e) {
      _log.warning('down hook failed (${e.runtimeType})');
    }
    start().then(
      (_) {},
      onError: (Object e) {
        _log.warning('rebind failed (${e.runtimeType})');
      },
    );
  }

  void _onRequest(HttpServer server, HttpRequest request) {
    try {
      if (server.connectionsInfo().active > limits.maxConnections) {
        refuseRequest(request, HttpStatus.serviceUnavailable);
        return;
      }
      final target = preCheck(request, port: server.port, token: token);
      if (target == null) return;
      unawaited(
        shelf_io
            .handleRequest(
              request,
              (r) => handler(r, target),
              poweredByHeader: null,
            )
            .catchError((Object e) {
              // A cut response (the client left, the body ended short).
              _log.fine('response cut (${e.runtimeType})');
            }),
      );
    } on Object catch (e) {
      _log.warning('request failed (${e.runtimeType})');
      refuseRequest(request, HttpStatus.internalServerError);
    }
  }
}
