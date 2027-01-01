import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/result.dart';
import '../../../playback/data/stream_proxy/proxy_limits.dart';
import '../../../playback/data/stream_proxy/proxy_refusal.dart';
import '../../../playback/data/stream_proxy/upstream_opener.dart'
    as core
    show ChunkOpen;
import '../../../playback/data/stream_proxy/upstream_opener.dart'
    hide ChunkOpen;
import '../../../playback/domain/remote_playback.dart';
import '../../../plugins/data/net/plugin_http.dart';
import '../../../plugins/data/net/plugin_http_stream.dart';
import 'remote_failure_map.dart';
import 'upstream_fetch.dart';
import 'upstream_headers.dart';
import 'upstream_judge.dart';

export '../../../playback/data/stream_proxy/upstream_opener.dart'
    show ChunkResult, ChunkPastEnd, UpstreamTarget;

typedef ChunkOpen = OpenedChunk<PluginHttpStreamHandle>;

class PluginUpstreamOpener implements UpstreamOpener {
  PluginUpstreamOpener(
    this.origin,
    this.site,
    this.client,
    this.limits,
    this.now, {
    this.onNoStore,
  });
  final UpstreamTarget origin;
  final UpstreamSite site;
  final PluginHttpClient client;
  final ProxyLimits limits;
  final DateTime Function() now;

  /// Called for an answer with `Cache-Control: no-store`, before any of its
  /// bytes is handed on.
  final void Function()? onNoStore;

  @override
  Future<UpstreamResult<ChunkResult>> open(
    UpstreamTarget target,
    int start,
    int? end, {
    required CancelToken cancel,
    required Duration deadline,
    bool Function()? takeRequest,
  }) async {
    final result = await openChunk(
      start,
      end ?? start + limits.chunkBytes - 1,
      start: target,
      origin: origin,
      site: site,
      client: client,
      limits: limits,
      cancel: cancel,
      deadline: deadline,
      takeRequest: takeRequest,
      now: now,
    );
    if (result case Ok(value: final ChunkOpen chunk)) {
      if (_forbidsStoring(chunk.handle.headers)) onNoStore?.call();
      return Ok(
        core.ChunkOpen(
          _PluginBody(chunk.handle, site, chunk.total),
          chunk.start,
          chunk.end,
          chunk.total,
          chunk.target,
          etag: headerOf(chunk.handle.headers, 'etag'),
        ),
      );
    }
    return result;
  }
}

bool _forbidsStoring(List<(String, String)> headers) => headers.any(
  (h) =>
      h.$1 == 'cache-control' &&
      h.$2.split(',').any((d) => d.trim().toLowerCase() == 'no-store'),
);

class _PluginBody implements UpstreamBody {
  _PluginBody(this.handle, this.site, this.totalLength);
  final PluginHttpStreamHandle handle;
  final UpstreamSite site;
  @override
  final int totalLength;
  @override
  int get status => handle.status;
  @override
  bool get rangeHonoured => true;
  @override
  Future<void> close() => handle.close();
  @override
  Future<UpstreamResult<UpstreamRead>> read({
    required int maxBytes,
    required Duration wait,
  }) async {
    final read = await handle.read(maxBytes: maxBytes, wait: wait);
    return switch (read) {
      Err(:final error) => Err(
        failureOfHttp(
          error,
          installId: site.installId,
          sourceName: site.sourceName,
        ),
      ),
      Ok(:final value) => Ok((
        bytes: value.bytes,
        isIdle: value.isIdle,
        done: value.done,
      )),
    };
  }
}

/// Opens the closed range [from]..[to] (both included) of the stream.
///
/// [start] is where to ask; [origin] is the stream URL with the plugin's
/// headers. A cached [start] that answers 403 or 410 is replaced once by
/// [origin], following its redirects again. Every hop is judged by the
/// request URL rules (`openFollowing`). Accepted: a `206` that starts at
/// [from], ends within [to], knows the total, is not encoded and makes the
/// minimum progress unless it reaches the end; a `416` is [ChunkPastEnd].
/// A `200` to a ranged request is refused (the upstream ignores `Range`).
/// The handle of every refused answer is closed. [deadline] bounds the
/// whole open, a re-follow included (default and cap `limits.chunkHeadDeadline`);
/// [takeRequest] is asked before every upstream request (see
/// [openFollowing]).
Future<UpstreamResult<ChunkResult>> openChunk(
  int from,
  int to, {
  required UpstreamTarget start,
  required UpstreamTarget origin,
  required UpstreamSite site,
  required PluginHttpClient client,
  required ProxyLimits limits,
  required CancelToken cancel,
  Duration? deadline,
  bool Function()? takeRequest,
  DateTime Function() now = DateTime.now,
}) async {
  RemoteFailure refusal(ProxyRefusal why) => failureOfRefusal(
    why,
    installId: site.installId,
    sourceName: site.sourceName,
  );

  if (from < 0 || to < from || to - from + 1 > limits.chunkBytes) {
    return Err(refusal(ProxyRefusal.badAnswer));
  }
  final clock = Stopwatch()..start();
  final cap = limits.chunkHeadDeadline;
  final allowed = deadline == null || deadline > cap ? cap : deadline;
  var target = start;
  var refollowed = false;
  while (true) {
    final opened = await openFollowing(
      target.url,
      target.headers,
      (start: from, end: to),
      site: site,
      headerOrigin: origin.url.origin,
      client: client,
      limits: limits,
      deadline: allowed - clock.elapsed,
      cancel: cancel,
      takeRequest: takeRequest,
    );
    final UpstreamOpen open;
    switch (opened) {
      case Err(:final error):
        return Err(error);
      case Ok(:final value):
        open = value;
    }
    final handle = open.handle;
    final status = handle.status;
    if ((status == 403 || status == 410) && target.cached && !refollowed) {
      await handle.close();
      refollowed = true;
      target = origin;
      continue;
    }
    if (status == 206) {
      final next = UpstreamTarget(
        open.finalUrl,
        open.headersUsed,
        cached: true,
      );
      final ok = _validRange(handle, from, to, limits);
      if (ok == null) {
        await handle.close();
        return Err(refusal(ProxyRefusal.badAnswer));
      }
      return Ok(ChunkOpen(handle, ok.start, ok.end, ok.total, next));
    }
    final retryAfter = headerOf(handle.headers, 'retry-after');
    final range = headerOf(handle.headers, 'content-range');
    await handle.close();
    if (status == 416) {
      final size =
          unsatisfiedRangeTotal(range) ?? parseContentRange(range)?.total;
      // A range inside the body is satisfiable: the upstream lies.
      return size == null || size > from
          ? Err(refusal(ProxyRefusal.badAnswer))
          : Ok(ChunkPastEnd(size));
    }
    if (status == 200) return Err(refusal(ProxyRefusal.rangeIgnored));
    return Err(
      failureOfStatus(
        status,
        installId: site.installId,
        sourceName: site.sourceName,
        now: now(),
        retryAfter: retryAfter,
      ),
    );
  }
}

/// The checked span of a `206`, or null when it must be refused.
({int start, int end, int total})? _validRange(
  PluginHttpStreamHandle handle,
  int from,
  int to,
  ProxyLimits limits,
) {
  if (isEncodedBody(handle.headers)) return null;
  final length = int.tryParse(headerOf(handle.headers, 'content-length') ?? '');
  final parsed = parseContentRange(headerOf(handle.headers, 'content-range'));
  final total = parsed?.total;
  if (parsed == null || total == null) return null;
  if (length != null && length != parsed.end - parsed.start + 1) return null;
  if (parsed.start != from || parsed.end > to) return null;
  if (parsed.end != total - 1) {
    final least = [
      limits.minChunkProgress,
      to - from + 1,
      total - from,
    ].reduce((a, b) => a < b ? a : b);
    if (parsed.end + 1 - from < least) return null;
  }
  return (start: parsed.start, end: parsed.end, total: total);
}
