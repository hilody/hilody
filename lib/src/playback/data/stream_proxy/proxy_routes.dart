import 'dart:io';

import 'package:shelf/shelf.dart';

/// The URI is the original, already token-checked request target.
/// Each route validates its remaining path and canonical spelling.
typedef RouteHandler = Future<Response> Function(Request request, Uri uri);

class ProxyRoutes {
  final _routes = <String, RouteHandler>{};
  void register(String prefix, RouteHandler handler) {
    if (_routes.containsKey(prefix)) throw StateError('Duplicate proxy route');
    _routes[prefix] = handler;
  }

  Future<Response> call(Request request, Uri uri) async {
    final parts = uri.pathSegments;
    final handler = parts.length < 2 ? null : _routes[parts[1]];
    if (handler == null) return Response(HttpStatus.notFound);
    return handler(request, uri);
  }
}
