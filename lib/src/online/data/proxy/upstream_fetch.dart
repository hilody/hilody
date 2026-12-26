import 'dart:typed_data';

import '../../../foundation/result.dart';
import '../../../playback/domain/remote_playback.dart';
import '../../../plugins/data/net/plugin_http.dart';
import '../../../plugins/data/net/plugin_http_stream.dart';
import '../../../foundation/async/cancel_token.dart';
import '../../../playback/data/stream_proxy/proxy_limits.dart';
import '../../../playback/data/stream_proxy/proxy_refusal.dart';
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

/// Whether any `content-encoding` of [headers] names an encoded body.
bool isEncodedBody(List<(String, String)> headers) => headers.any((h) {
  final value = h.$2.trim().toLowerCase();
  return h.$1 == 'content-encoding' && value.isNotEmpty && value != 'identity';
});

/// Opens `GET url` for the closed [range] on [client]'s pinned transport and
/// follows at most `limits.maxRedirects` redirects by hand. Every URL is
/// judged before it is requested: the first against the hosts of [site], a
/// redirect target by [judgeRedirectedUrl] (any public host). [redirected]
/// says that [url] itself was reached through a redirect of an earlier open;
/// the caller must then have judged the stream URL it started from. The
/// plugin headers are cut to an allow-list from the first hop whose host is
/// not [originHost] on, for the rest of the chain. One [deadline] covers the
/// whole chain. A returned handle is open; every other path closes it.
/// [url] is judged from a parsed value, which no longer shows a spelled
/// `:443`: the caller must judge the raw first URL with `judgeUpstreamUrl`.
/// [takeRequest], when given, is called before every upstream request; a
/// `false` answer (budget spent) refuses the chain as a bad answer. A head
/// timeout (a socket connected, no head came) is `busy`; a failed or timed
/// out lookup or connection is `offline`.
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
  bool redirected = false,
  bool Function()? takeRequest,
}) async {
  RemoteFailure refusal(ProxyRefusal why) => failureOfRefusal(
    why,
    installId: site.installId,
    sourceName: site.sourceName,
  );
  RemoteFailure? ended(PluginHttpFailure why, int hop) => failureOfHttp(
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
    // The judge re-parses the URL and answers with a normalised copy: use it
    // for the verdict and the host only. The request, and the URL kept as
    // final, stay [current], so a playlist URL keeps its raw path and query.
    final judged = hop > 0 || redirected
        ? judgeRedirectedUrl(current)
        : judgeKnownUrl(current, site);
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
        url: current,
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
      return Ok(UpstreamOpen(handle, current, headers));
    }
    final location = headerOf(handle.headers, 'location')?.trim();
    await handle.close();
    if (hop >= limits.maxRedirects ||
        location == null ||
        location.isEmpty ||
        Uri.tryParse(location) == null) {
      return Err(refusal(ProxyRefusal.badAnswer));
    }
    final target = judgeRedirectTarget(location, judged);
    if (target == null) return Err(refusal(ProxyRefusal.redirectBlocked));
    current = target;
  }
}
