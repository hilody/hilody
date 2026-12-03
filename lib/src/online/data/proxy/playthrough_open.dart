import 'dart:typed_data';

import '../../../foundation/result.dart';
import '../../../playback/data/remote_open_coordinator.dart' show OpenClock;
import '../../../plugins/data/net/plugin_http.dart';
import '../../../plugins/data/net/plugin_http_stream.dart';
import '../../domain/contract/stream_answer.dart' show StreamContainer;
import '../run/streaming_run_client.dart';
import 'hls/hls_play_open.dart';
import 'hls/hls_timing.dart';
import 'install_view.dart';
import 'media_sniff.dart';
import 'open_retry.dart';
import 'playthrough.dart';
import 'proxy_limits.dart';
import 'proxy_refusal.dart';
import 'remote_failure_map.dart';
import 'stream_resolve.dart';
import 'upstream_chunk.dart';

const _cancelled = OpenFailed(null);

/// The shared open of [p]: resolve, first chunk, full-window sniff. The probe
/// handle is always closed. On success [p] holds format, total, head, digest,
/// answer and target. [left] is the time the call that began it has left.
/// A cached answer the origin refuses (403 / 410 at open) is resolved once
/// more with `fresh`, inside the same [left] budget.
Future<OpenOutcome> openPlaythrough(
  Playthrough p,
  InstallView view, {
  required StreamingRunClient runs,
  required PluginHttpClient http,
  required ProxyLimits limits,
  required OpenClock clock,
  required Duration Function() left,
}) async {
  return openWithFreshRetry(
    p,
    view,
    left: left,
    once: ({required fresh}) => _openOnce(
      p,
      view,
      runs: runs,
      http: http,
      limits: limits,
      clock: clock,
      left: left,
      fresh: fresh,
    ),
  );
}

Future<OpenOutcome> _openOnce(
  Playthrough p,
  InstallView view, {
  required StreamingRunClient runs,
  required PluginHttpClient http,
  required ProxyLimits limits,
  required OpenClock clock,
  required Duration Function() left,
  required bool fresh,
}) async {
  OpenFailed refused(ProxyRefusal why) => OpenFailed(
    failureOfRefusal(why, installId: view.installId, sourceName: view.name),
  );
  if (p.token.isCancelled) return _cancelled;
  final budget = left();
  final resolveTimer = Stopwatch()..start();
  final resolved = await resolveStream(
    runs,
    view,
    p.itemId,
    cancel: p.run,
    deadline: budget < limits.resolveDeadline ? budget : limits.resolveDeadline,
    clock: clock,
    fresh: fresh,
  );
  final ResolvedStream stream;
  switch (resolved) {
    case ResolveAbandoned():
      return _cancelled;
    case ResolveFailed(:final failure):
      return OpenFailed(failure);
    case ResolvedStream():
      stream = resolved;
  }
  if (p.token.isCancelled) return _cancelled;
  p.answer = stream.answer;
  if (stream.answer.container == StreamContainer.hls) {
    logHlsTiming('resolve', resolveTimer.elapsedMilliseconds);
    return openHlsPlaythrough(
      p,
      view,
      http: http,
      limits: limits,
      clock: clock,
      left: left,
    );
  }
  final origin = UpstreamTarget(stream.answer.url, stream.answer.headers);
  final chunk = await openChunk(
    0,
    limits.chunkBytes - 1,
    start: origin,
    origin: origin,
    site: view.site,
    client: http,
    limits: limits,
    cancel: p.token,
    now: clock.now,
    deadline: left(),
  );
  final ChunkOpen open;
  switch (chunk) {
    case Err(:final error):
      return OpenFailed(p.token.isCancelled ? null : error);
    case Ok(value: ChunkPastEnd()):
      return refused(ProxyRefusal.badAnswer);
    case Ok(:final value):
      open = value as ChunkOpen;
  }
  try {
    if (p.token.isCancelled) return _cancelled;
    return await _sniff(p, view, open, limits, left);
  } finally {
    await open.handle.close();
  }
}

Future<OpenOutcome> _sniff(
  Playthrough p,
  InstallView view,
  ChunkOpen open,
  ProxyLimits limits,
  Duration Function() left,
) async {
  OpenFailed refused(ProxyRefusal why) => OpenFailed(
    failureOfRefusal(why, installId: view.installId, sourceName: view.name),
  );
  final builder = BytesBuilder();
  // A tag plus padding and one frame is the most a decision may need.
  final cap = limits.maxTagBytes + 2 * limits.markerScan;
  while (true) {
    final remaining = left();
    if (remaining <= Duration.zero) return refused(ProxyRefusal.timeout);
    final read = await open.handle.read(
      maxBytes: limits.readBytes,
      wait: remaining < limits.stall ? remaining : limits.stall,
    );
    // Our own cancel closes the handle: that is no network failure.
    if (p.token.isCancelled || p.closing) return _cancelled;
    final PluginStreamRead value;
    switch (read) {
      case Err(:final error):
        return OpenFailed(
          failureOfHttp(
            error,
            installId: view.installId,
            sourceName: view.name,
          ),
        );
      case Ok(value: final v):
        value = v;
    }
    if (value.isIdle) return refused(ProxyRefusal.timeout);
    builder.add(value.bytes);
    final bytes = builder.toBytes();
    // A body that ended early is decided on what it held.
    final decision = sniffMedia(
      bytes,
      total: value.done ? bytes.length : open.total,
      limits: limits,
    );
    switch (decision) {
      case SniffFormat(:final format):
        p.format = format;
        p.total = open.total;
        p.target = open.target;
        p.setHead(bytes);
        return const OpenDone();
      case SniffRefused():
        return refused(ProxyRefusal.formatUnsupported);
      case SniffNeedMore():
        if (value.done || bytes.length > cap) {
          return refused(ProxyRefusal.formatUnsupported);
        }
    }
  }
}
