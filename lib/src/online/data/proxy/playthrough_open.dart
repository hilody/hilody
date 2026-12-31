import 'package:logging/logging.dart';

import '../../../foundation/result.dart';
import '../../../playback/data/remote_open_coordinator.dart' show OpenClock;
import '../../../playback/data/stream_proxy/cached_opener.dart';
import '../../../playback/data/stream_proxy/network_wake.dart';
import '../../../playback/data/stream_proxy/playthrough_sniff.dart';
import '../../../playback/data/stream_proxy/proxy_limits.dart';
import '../../../playback/data/stream_proxy/proxy_refusal.dart';
import '../../../playback/data/stream_proxy/upstream_opener.dart';
import '../../../plugins/data/net/plugin_http.dart';
import '../../domain/contract/stream_answer.dart' show StreamContainer;
import '../run/streaming_run_client.dart';
import '../../../playback/domain/playback_notice.dart';
import 'answer_validity.dart';
import 'hls/hls_adopt.dart';
import 'hls/hls_play_open.dart';
import 'hls/hls_timing.dart';
import 'install_view.dart';
import 'open_retry.dart';
import 'plugin_playthrough.dart';
import 'stream_refresh.dart';
import 'stream_resolve.dart';
import 'upstream_chunk.dart' show PluginUpstreamOpener;

const _cancelled = OpenFailed(null);

final _log = Logger('online.proxy');

/// The shared open of [p]: resolve, first chunk, full-window sniff. The probe
/// handle is always closed. On success [p] holds format, total, head, digest,
/// answer and target. [left] is the time the call that began it has left.
/// A cached answer the origin refuses (403 / 410 at open) is resolved once
/// more with `fresh`, inside the same [left] budget.
///
/// [attachCache] gives each try its own stream cache state, and says whether
/// the plugin has to answer anew. A complete stored copy opens without any
/// resolve.
Future<OpenOutcome> openPlaythrough(
  Playthrough p,
  InstallView view, {
  required StreamingRunClient runs,
  required InstallLookup installs,
  required PluginHttpClient http,
  required ProxyLimits limits,
  required OpenClock clock,
  required Duration Function() left,
  NetworkWake? wake,
  bool urgent = true,
  void Function()? beforeUrgent,
  Future<bool> Function()? attachCache,
}) async {
  return openWithFreshRetry(
    p,
    view,
    left: left,
    once: ({required fresh}) async {
      var stale = false;
      if (attachCache != null) {
        stale = await attachCache();
        if (p.token.isCancelled) return _cancelled;
        final stored = await openStored(p, view.name, limits, left);
        if (stored != null) {
          if (stored is OpenDone) {
            p.fromStore = true;
            p.answerGen = 1;
            _logOpened(p, 'from the store, ${p.total} bytes');
          }
          return stored;
        }
      }
      return _openOnce(
        p,
        view,
        runs: runs,
        installs: installs,
        http: http,
        limits: limits,
        clock: clock,
        left: left,
        wake: wake,
        fresh: fresh || stale,
        urgent: urgent,
        beforeUrgent: beforeUrgent,
      );
    },
  );
}

/// Only the track uid and byte counts: no URL, title or locator.
void _logOpened(Playthrough p, String what) {
  if (p.cacheSession case final session?) {
    _log.info('plugin stream ${session.trackUid}: $what');
  }
}

Future<OpenOutcome> _openOnce(
  Playthrough p,
  InstallView view, {
  required StreamingRunClient runs,
  required InstallLookup installs,
  required PluginHttpClient http,
  required ProxyLimits limits,
  required OpenClock clock,
  required Duration Function() left,
  required NetworkWake? wake,
  required bool fresh,
  required bool urgent,
  required void Function()? beforeUrgent,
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
    urgent: urgent,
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
  // The segment fetch the open of an HLS stream starts reads this.
  p.answerGen = 1;
  // The refresh exists once the open succeeded: the early renewal and the
  // reaction to a 403 both start from the answer the open used.
  void arm(RefreshAdopt adopt) {
    p.validUntil = validUntil(stream.answer, clock.now(), limits.expiryMargin);
    p.refresh = StreamRefresh(
      p,
      runs: runs,
      installs: installs,
      clock: clock,
      limits: limits,
      adopt: adopt,
      beforeUrgent: beforeUrgent,
    );
  }

  if (stream.answer.container == StreamContainer.hls) {
    // HLS is not stored.
    p.cacheSession?.dropOutdated();
    p.cacheSession?.close();
    p.cacheSession = null;
    logHlsTiming('resolve', resolveTimer.elapsedMilliseconds);
    final out = await openHlsPlaythrough(
      p,
      view,
      installs: installs,
      http: http,
      limits: limits,
      clock: clock,
      left: left,
    );
    if (out is OpenDone) {
      arm(adoptHls(p, client: http, limits: limits, clock: clock, wake: wake));
    }
    return out;
  }
  final origin = UpstreamTarget(stream.answer.url, stream.answer.headers);
  final opener = PluginUpstreamOpener(
    origin,
    view.site,
    http,
    limits,
    clock.now,
    onNoStore: () => p.cacheSession?.forbid(),
  );
  final session = p.cacheSession;
  final storedBefore = session?.current?.ranges.length ?? 0;
  final UpstreamOpener upstream = session == null
      ? opener
      : CachedOpener(
          session,
          opener,
          failureOfRefusal(
            ProxyRefusal.badAnswer,
            installId: view.installId,
            sourceName: view.name,
          ),
        );
  // One read of the start, and whether it came from the stored copy.
  Future<(OpenOutcome, bool)> fetch() async {
    final chunk = await upstream.open(
      origin,
      0,
      limits.chunkBytes - 1,
      cancel: p.token,
      deadline: left(),
    );
    final ChunkOpen open;
    switch (chunk) {
      case Err(:final error):
        return (OpenFailed(p.token.isCancelled ? null : error), false);
      case Ok(value: ChunkPastEnd()):
        return (refused(ProxyRefusal.badAnswer), false);
      case Ok(:final value):
        open = value as ChunkOpen;
    }
    try {
      if (p.token.isCancelled) return (_cancelled, false);
      final out = await sniffPlaythrough(
        p,
        view.name,
        open,
        upstream,
        limits,
        left,
      );
      return (out, open.fromStore);
    } finally {
      await open.handle.close();
    }
  }

  var (out, fromStore) = await fetch();
  // The stored start failed the format check, or its file a read: this one
  // reads upstream, once.
  final broken = session?.broken ?? false;
  if (out is OpenFailed &&
      (broken ||
          fromStore &&
              out.failure?.cause == RemoteFailureCause.formatUnsupported) &&
      !p.token.isCancelled) {
    if (broken) session!.discard();
    (out, _) = await fetch();
  }
  if (out is OpenDone) {
    _logOpened(
      p,
      'from the network, ${p.total} bytes, $storedBefore stored before',
    );
    arm(adoptProgressive(p));
  }
  return out;
}
