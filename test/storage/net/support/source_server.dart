import 'dart:async';
import 'dart:io';

import '../../../online/proxy/support/proxy_cert.dart';

/// What a test server saw of one request.
class SeenRequest {
  SeenRequest(this.method, this.uri, this.headers);

  final String method;
  final Uri uri;

  /// Lower-case name to first value.
  final Map<String, String> headers;
}

typedef ServerHandler = FutureOr<void> Function(HttpRequest request, int n);

/// A loopback HTTP or HTTPS server whose behaviour each test sets. HTTPS uses
/// the self-signed certificate of the proxy tests, which no client trusts.
class SourceServer {
  SourceServer._(this._server, this.secure) {
    _server.listen((request) async {
      final n = ++_count;
      requests.add(
        SeenRequest(request.method, request.uri, {
          for (final name in _watched) name: ?request.headers.value(name),
        }),
      );
      try {
        await handler(request, n);
      } catch (_) {
        // A client that went away mid-answer is part of the tests.
      }
    });
  }

  static const _watched = ['authorization', 'range', 'x-token', 'host'];

  static Future<SourceServer> start({
    bool secure = false,
    InternetAddress? address,
  }) async {
    final bind = address ?? InternetAddress.loopbackIPv4;
    final server = secure
        ? await HttpServer.bindSecure(bind, 0, proxyServerContext())
        : await HttpServer.bind(bind, 0);
    return SourceServer._(server, secure);
  }

  final HttpServer _server;
  final bool secure;
  final requests = <SeenRequest>[];
  int _count = 0;

  /// Answers 200 `ok` until a test sets something else.
  ServerHandler handler = (request, _) async {
    await request.response.close();
  };

  int get port => _server.port;
  String get scheme => secure ? 'https' : 'http';

  Uri url([String path = '/', String host = '127.0.0.1']) =>
      Uri.parse('$scheme://$host:$port$path');

  Future<void> close() => _server.close(force: true);
}

/// Ends [request] without any answer, dropping the connection.
Future<void> dropConnection(HttpRequest request) async {
  final socket = await request.response.detachSocket(writeHeaders: false);
  socket.destroy();
}

/// A port nothing listens on.
Future<int> closedPort() async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = server.port;
  await server.close();
  return port;
}
