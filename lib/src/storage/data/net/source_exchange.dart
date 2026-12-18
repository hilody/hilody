import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../../domain/net/source_net_error.dart';
import 'source_call.dart';

/// Largest JSON or XML answer read into memory.
const sourceMaxApiBytes = 32 * 1024 * 1024;

const _redirectStatuses = {301, 302, 303, 307, 308};

/// Whether [status] is a redirect that carries a `Location`.
bool followsRedirect(HttpClientResponse response) =>
    _redirectStatuses.contains(response.statusCode) &&
    (response.headers[HttpHeaders.locationHeader]?.isNotEmpty ?? false);

/// A redirect may stay on the same origin (same scheme, host and effective
/// port) or upgrade `http` to `https` on the same host when the port stays the
/// same or changes from default 80 to default 443. Any other target —
/// including another host, an `https` to `http` downgrade, or any other port
/// change — is refused so credentials and request bodies follow only allowed
/// redirects.
bool isSafeRedirect(Uri from, Uri to) {
  if (to.userInfo.isNotEmpty || to.host.isEmpty) return false;
  if (!from.isScheme('http') && !from.isScheme('https')) return false;
  if (!to.isScheme('http') && !to.isScheme('https')) return false;
  if (from.host.toLowerCase() != to.host.toLowerCase()) return false;
  final fromPort = _port(from);
  final toPort = _port(to);
  if (from.scheme.toLowerCase() == to.scheme.toLowerCase()) {
    return fromPort == toPort;
  }
  if (from.isScheme('http') && to.isScheme('https')) {
    return fromPort == toPort || (fromPort == 80 && toPort == 443);
  }
  return false;
}

int _port(Uri url) =>
    url.hasPort ? url.port : (url.isScheme('https') ? 443 : 80);

/// Header names in lower case; repeated headers joined with `, `.
Map<String, String> flatHeaders(HttpHeaders headers) {
  final out = <String, String>{};
  headers.forEach(
    (name, values) => out[name.toLowerCase()] = values.join(', '),
  );
  return out;
}

/// Closes the connection without reading the body.
Future<void> discard(HttpClientResponse response) async {
  final sub = response.listen((_) {}, onError: (_) {});
  await sub.cancel();
}

/// Reads the whole body, at most [maxBytes]. A call stopped meanwhile
/// cancels the read. Over the limit (declared or counted) throws a
/// `protocol` error and closes the connection.
Future<Uint8List> readLimited(
  HttpClientResponse response,
  SourceCall call, {
  int maxBytes = sourceMaxApiBytes,
}) async {
  const tooLarge = SourceNetError(SourceNetErrorKind.protocol);
  if (response.contentLength > maxBytes) {
    await discard(response);
    throw tooLarge;
  }
  final out = BytesBuilder(copy: false);
  final done = Completer<Uint8List>();
  late final StreamSubscription<List<int>> sub;
  sub = response.listen(
    (chunk) {
      out.add(chunk);
      if (out.length > maxBytes && !done.isCompleted) {
        done.completeError(tooLarge);
        sub.cancel();
      }
    },
    onError: (Object e) {
      if (!done.isCompleted) done.completeError(e);
    },
    onDone: () {
      if (!done.isCompleted) done.complete(out.takeBytes());
    },
    cancelOnError: true,
  );
  call.onStop(() {
    final kind = call.reason!;
    sub.cancel();
    if (!done.isCompleted) done.completeError(StoppedCall(kind));
  });
  try {
    return await done.future;
  } finally {
    call.onStop(null);
  }
}
