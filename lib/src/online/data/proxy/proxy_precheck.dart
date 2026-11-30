import 'dart:io';

import 'proxy_paths.dart';
import 'proxy_token.dart';

/// Answers [request] with [status], no body and no CORS header, and closes
/// the connection after it.
void refuseRequest(HttpRequest request, int status) {
  try {
    request.response
      ..statusCode = status
      ..persistentConnection = false
      ..contentLength = 0
      ..close().then((_) {}, onError: (Object _) {});
  } on Object {
    // The client is gone: nothing to answer.
  }
}

/// Checks [request] on the dart:io side, before shelf sees it: shelf builds
/// its URL from the Host header and the request target, so a bad value there
/// would be believed. Answers and returns null on a refusal.
///
/// 1. The raw `Host` is exactly `127.0.0.1:<port>` (DNS rebinding), there is
///    no `x-forwarded-*` header and the target is origin-form: no scheme, no
///    authority (`//host/…`). Else 404.
/// 2. The method is GET or HEAD. Else 405.
/// 3. No query, a proxy path and the token. Else 404.
ProxyTarget? preCheck(
  HttpRequest request, {
  required int port,
  required ProxyToken token,
}) {
  final uri = request.uri;
  var forwarded = false;
  request.headers.forEach((name, _) {
    if (name.toLowerCase().startsWith('x-forwarded-')) forwarded = true;
  });
  if (request.headers.value('host') != '127.0.0.1:$port' ||
      forwarded ||
      uri.hasScheme ||
      uri.hasAuthority) {
    refuseRequest(request, HttpStatus.notFound);
    return null;
  }
  if (request.method != 'GET' && request.method != 'HEAD') {
    refuseRequest(request, HttpStatus.methodNotAllowed);
    return null;
  }
  final segments = uri.pathSegments;
  // The constant-time token compare goes first: the path equality below
  // would stop at the first differing character.
  final target =
      uri.hasQuery || segments.isEmpty || !token.matches(segments.first)
      ? null
      : matchProxyPath(segments, uri.path, token: token.value);
  if (target == null) {
    refuseRequest(request, HttpStatus.notFound);
    return null;
  }
  return target;
}
