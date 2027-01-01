import 'dart:typed_data';

import '../../../../foundation/result.dart';
import '../../../../playback/domain/remote_playback.dart';
import '../../../../plugins/data/net/plugin_http.dart';
import '../../../../plugins/data/net/plugin_http_stream.dart';
import '../../../../foundation/async/cancel_token.dart';
import '../../../../playback/data/stream_proxy/proxy_limits.dart';
import '../../../../playback/data/stream_proxy/proxy_refusal.dart';
import '../remote_failure_map.dart';
import '../upstream_fetch.dart';
import '../upstream_judge.dart';
import 'hls_whole_head.dart';
import 'hls_whole_result.dart';

export 'hls_whole_result.dart';

/// Reads the whole resource at [url] (at most [cap] bytes) through
/// [openFollowing]: closed range `0..cap-1`, every hop judged, plugin headers
/// cut cross-origin. Accepts a `206` that starts at 0 with a total of at most
/// [cap], or a `200` whose `content-length` (when sent) is at most [cap]; an
/// encoded body is refused. Reads in `limits.readBytes` pieces, each waiting
/// at most `limits.stall`, the whole fetch (connect included) within
/// [deadline]. A [headDeadline] shorter than that bounds the connect and the
/// head only, so a socket that connects and never answers is cut early. The
/// handle is closed on every path. Nothing is thrown.
Future<WholeResult> fetchWhole(
  Uri url,
  Map<String, String> headers, {
  required String headerOrigin,
  required UpstreamSite site,
  required PluginHttpClient client,
  required ProxyLimits limits,
  required int cap,
  required Duration deadline,
  required CancelToken cancel,
  Duration? headDeadline,
  bool Function()? takeRequest,
  void Function()? onNoStore,
}) async {
  RemoteFailure refusal(ProxyRefusal why) => failureOfRefusal(
    why,
    installId: site.installId,
    sourceName: site.sourceName,
  );
  final clock = Stopwatch()..start();
  final opened = await openFollowing(
    url,
    headers,
    (start: 0, end: cap - 1),
    site: site,
    headerOrigin: headerOrigin,
    client: client,
    limits: limits,
    deadline: headDeadline != null && headDeadline < deadline
        ? headDeadline
        : deadline,
    cancel: cancel,
    takeRequest: takeRequest,
  );
  final UpstreamOpen open;
  switch (opened) {
    case Err(:final error):
      return WholeFailed(error);
    case Ok(:final value):
      open = value;
  }
  final handle = open.handle;
  try {
    final status = handle.status;
    if (status < 200 || status >= 300) {
      return WholeStatus(status, headerOf(handle.headers, 'retry-after'));
    }
    if (forbidsStoring(handle.headers)) onNoStore?.call();
    if (isEncodedBody(handle.headers)) {
      return WholeFailed(refusal(ProxyRefusal.badAnswer));
    }
    final expected = expectedWholeLength(status, handle.headers, cap);
    switch (expected) {
      case WholeLengthTooBig():
        return const WholeTooLarge();
      case WholeLengthBad():
        return WholeFailed(refusal(ProxyRefusal.badAnswer));
      case WholeLengthKnown(:final bytes):
        return await _readBody(
          handle,
          open,
          bytes,
          cap: cap,
          limits: limits,
          clock: clock,
          deadline: deadline,
          cancel: cancel,
          refusal: refusal,
          site: site,
        );
    }
  } finally {
    await handle.close();
  }
}

Future<WholeResult> _readBody(
  PluginHttpStreamHandle handle,
  UpstreamOpen open,
  int? expected, {
  required int cap,
  required ProxyLimits limits,
  required Stopwatch clock,
  required Duration deadline,
  required CancelToken cancel,
  required RemoteFailure Function(ProxyRefusal) refusal,
  required UpstreamSite site,
}) async {
  final out = BytesBuilder(copy: false);
  var size = 0;
  while (true) {
    if (cancel.isCancelled) return const WholeFailed(null);
    final left = deadline - clock.elapsed;
    if (left <= Duration.zero) {
      return WholeFailed(refusal(ProxyRefusal.timeout));
    }
    final read = await handle.read(
      maxBytes: limits.readBytes,
      wait: left < limits.stall ? left : limits.stall,
    );
    switch (read) {
      case Err(:final error):
        if (cancel.isCancelled) return const WholeFailed(null);
        return WholeFailed(
          failureOfHttp(
            error,
            installId: site.installId,
            sourceName: site.sourceName,
          ),
        );
      case Ok(:final value):
        if (value.done) {
          if (expected != null && size != expected) {
            return WholeFailed(refusal(ProxyRefusal.badAnswer));
          }
          return WholeOk(out.takeBytes(), open.finalUrl, crossed: open.crossed);
        }
        if (value.isIdle) return WholeFailed(refusal(ProxyRefusal.timeout));
        size += value.bytes.length;
        if (size > cap) return const WholeTooLarge();
        out.add(value.bytes);
    }
  }
}
