import 'dart:typed_data';

import '../../../foundation/result.dart';
import '../../../playback/domain/remote_playback.dart';
import '../../../plugins/data/net/plugin_http.dart';
import '../../../plugins/data/net/plugin_http_stream.dart';
import '../../../plugins/domain/net/cancel_token.dart';
import 'proxy_limits.dart';
import 'proxy_refusal.dart';
import 'remote_failure_map.dart';
import 'upstream_judge.dart';
import 'upstream_request.dart';

/// A value or the failure to record. A null failure means the caller
/// cancelled: nothing is recorded.
typedef UpstreamResult<T> = Result<T, RemoteFailure?>;

/// An upstream response whose head is in: the [handle] to read, the URL it
/// finally came from and the headers that were sent to it. Never printed:
/// the URL and headers can carry credentials.
class UpstreamOpen {
  const UpstreamOpen(this.handle, this.finalUrl, this.headersUsed);

  final PluginHttpStreamHandle handle;
  final Uri finalUrl;
  final Map<String, String> headersUsed;

  @override
  String toString() => 'UpstreamOpen';
}

const _redirects = {301, 302, 303, 307, 308};

/// First value of header [name] (lower-case) of [headers], or null.
String? headerOf(List<(String, String)> headers, String name) {
  for (final (key, value) in headers) {
    if (key == name) return value;
  }
  return null;
}

/// Opens `GET url` for the closed [range] on [client]'s pinned transport and
/// follows at most `limits.maxRedirects` redirects by hand. Every URL (the
/// first included) is judged against [site] before it is requested; the
/// plugin headers are cut to an allow-list from the first hop whose host is
/// not [originHost] on, for the rest of the chain. One [deadline] covers the
/// whole chain. A returned handle is open; every other path closes it.
/// [url] is judged from a parsed value, which no longer shows a spelled
/// `:443`: the caller must judge the raw first URL with `judgeUpstreamUrl`.
/// [takeRequest], when given, is called before every upstream request; a
/// `false` answer (budget spent) refuses the chain as a bad answer. Any
/// timeout (lookup, connect or head) is `busy`; a failed lookup or connection
/// is `offline`.
/// Nothing is thrown and no failure carries a URL, host or header.
Future<UpstreamResult<UpstreamOpen>> openFollowing(
  Uri url,
  Map<String, String> pluginHeaders,
  ({int start, int end}) range, {
  required UpstreamSite site,
  required String originHost,
  required PluginHttpClient client,
  required ProxyLimits limits,
  required Duration deadline,
  required CancelToken cancel,
  bool Function()? takeRequest,
}) async {
  RemoteFailure refusal(ProxyRefusal why) => failureOfRefusal(
    why,
    installId: site.installId,
    sourceName: site.sourceName,
  );
  // `PluginHttpFailure.timeout` covers lookup, connect and head timeouts and
  // they cannot be told apart here, so all of them map to busy.
  RemoteFailure? ended(PluginHttpFailure why, int hop) =>
      why == PluginHttpFailure.timeout
      ? plainFailure(
          RemoteFailureKind.busy,
          site.installId,
          site.sourceName,
          codeTimeout,
        )
      : failureOfHttp(
          why,
          installId: site.installId,
          sourceName: site.sourceName,
          onHop: hop > 0,
        );

  final clock = Stopwatch()..start();
  final streams = PluginHttpStreamClient(client);
  var current = url;
  var stripped = false;
  for (var hop = 0; ; hop++) {
    if (cancel.isCancelled) return const Err(null);
    final judged = judgeKnownUrl(current, site);
    if (judged == null) {
      return Err(
        refusal(
          hop == 0 ? ProxyRefusal.blockedHost : ProxyRefusal.redirectBlocked,
        ),
      );
    }
    final remaining = deadline - clock.elapsed;
    if (remaining <= Duration.zero) {
      return Err(ended(PluginHttpFailure.timeout, hop));
    }
    if (takeRequest != null && !takeRequest()) {
      return Err(refusal(ProxyRefusal.badAnswer));
    }
    stripped = stripped || judged.host != originHost;
    final headers = requestHeadersFor(
      pluginHeaders,
      range,
      crossHost: stripped,
    );
    final opened = await streams.open(
      PluginHttpRequest(
        method: 'GET',
        url: judged,
        headers: headers,
        body: Uint8List(0),
      ),
      deadline: remaining,
      cancel: cancel,
    );
    final PluginHttpStreamHandle handle;
    switch (opened) {
      case Err(:final error):
        return Err(ended(error, hop));
      case Ok(:final value):
        handle = value;
    }
    if (cancel.isCancelled) {
      await handle.close();
      return const Err(null);
    }
    if (!_redirects.contains(handle.status)) {
      return Ok(UpstreamOpen(handle, judged, headers));
    }
    final location = headerOf(handle.headers, 'location')?.trim();
    await handle.close();
    if (hop >= limits.maxRedirects ||
        location == null ||
        location.isEmpty ||
        Uri.tryParse(location) == null) {
      return Err(refusal(ProxyRefusal.badAnswer));
    }
    final target = judgeRedirectTarget(location, judged, site);
    if (target == null) return Err(refusal(ProxyRefusal.redirectBlocked));
    current = target;
  }
}
