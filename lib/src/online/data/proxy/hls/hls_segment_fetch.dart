import 'dart:math' as math;
import 'dart:typed_data';

import 'package:logging/logging.dart';

import '../../../../playback/data/remote_open_coordinator.dart' show OpenClock;
import '../../../../playback/domain/remote_playback.dart';
import '../../../../plugins/data/net/plugin_http.dart';
import '../../../../plugins/domain/net/cancel_token.dart';
import '../proxy_limits.dart';
import '../proxy_refusal.dart';
import '../upstream_judge.dart';
import 'flat_refusal.dart';
import 'fmp4_segment_check.dart';
import 'hls_failure.dart';
import 'hls_fetch.dart';
import 'hls_open.dart' show HlsFlat;

final _log = Logger('online.proxy');

/// What one segment demand found.
sealed class SegmentRead {
  const SegmentRead();
}

/// A checked, stripped segment: what goes first in its slot.
final class SegmentOk extends SegmentRead {
  const SegmentOk(this.bytes);

  final Uint8List bytes;

  @override
  String toString() => 'SegmentOk(${bytes.length} bytes)';
}

/// The segment is not coming. A null [failure] means cancelled (the body
/// left, the playthrough ended): nothing is recorded for it.
final class SegmentCut extends SegmentRead {
  const SegmentCut(this.failure);

  final RemoteFailure? failure;
}

/// Fetches one segment of [flat]: [Future] of [SegmentRead].
typedef SegmentFetch = Future<SegmentRead> Function(
  int k, {
  required CancelToken cancel,
  bool Function()? takeRequest,
});

/// Whole segment, then check, strip and the length guard.
///
/// One per playthrough: it remembers the stripped length of every segment it
/// served (`0` = unknown), so a refetch of another length (the origin
/// re-encoded it) is refused instead of shifting the `free` header of the
/// slot.
class SegmentFetcher {
  SegmentFetcher({
    required this.flat,
    required this.site,
    required this.client,
    required this.limits,
    required this.clock,
    this.retryDelay = const Duration(milliseconds: 500),
  }) : _served = Int32List(flat.layout.segmentCount);

  final HlsFlat flat;
  final UpstreamSite site;
  final PluginHttpClient client;
  final ProxyLimits limits;
  final OpenClock clock;

  /// Wait before the one retry of a transient failure.
  final Duration retryDelay;
  final Int32List _served;

  /// The failure of a segment that cannot be served.
  RemoteFailure badAnswer() => failureOfRefusal(
    ProxyRefusal.badAnswer,
    installId: site.installId,
    sourceName: site.sourceName,
  );

  /// Segment [k]. The fetch asks [takeRequest] before every upstream request
  /// and stops when [cancel] fires. One retry, after [retryDelay], for a
  /// transient failure (network error, timeout, 5xx), inside the one demand
  /// budget; each attempt asks [takeRequest] like any request, so a retry
  /// spends the body's budget. A 403, a 410 or a refused segment is not
  /// retried. Nothing is thrown.
  Future<SegmentRead> fetch(
    int k, {
    required CancelToken cancel,
    bool Function()? takeRequest,
  }) async {
    final layout = flat.layout;
    if (k < 0 || k >= layout.segmentCount) return const SegmentCut(null);
    final cap = math.min(layout.slotSizeOf(k) - 8, limits.maxSegmentBytes);
    final spent = Stopwatch()..start();
    for (var attempt = 0; ; attempt++) {
      final left = limits.demandBudget - spent.elapsed;
      if (left <= Duration.zero) {
        return SegmentCut(
          failureOfRefusal(
            ProxyRefusal.timeout,
            installId: site.installId,
            sourceName: site.sourceName,
          ),
        );
      }
      final got = await fetchWhole(
        flat.segmentUris[k],
        flat.origin.headers,
        originHost: flat.originHost,
        site: site,
        client: client,
        limits: limits,
        cap: cap,
        deadline: left,
        cancel: cancel,
        takeRequest: takeRequest,
      );
      if (cancel.isCancelled) return const SegmentCut(null);
      if (attempt == 0 && _transient(got)) {
        _log.info('hls segment retry (${site.installId})');
        await Future<void>.delayed(retryDelay);
        if (cancel.isCancelled) return const SegmentCut(null);
        continue;
      }
      switch (got) {
        case WholeOk(:final bytes):
          return _checked(k, bytes, cap);
        case WholeTooLarge():
          _log.info('hls segment too large (${site.installId})');
          return SegmentCut(badAnswer());
        default:
          return SegmentCut(failureOfWhole(got, 'segment', site, clock.now));
      }
    }
  }

  static bool _transient(WholeResult r) => switch (r) {
    WholeStatus(:final status) => status >= 500,
    WholeFailed(:final failure?) =>
      failure.kind == RemoteFailureKind.offline ||
          failure.kind == RemoteFailureKind.busy,
    _ => false,
  };

  SegmentRead _checked(int k, Uint8List bytes, int cap) {
    final layout = flat.layout;
    final CheckedSegment checked;
    try {
      checked = checkSegment(
        bytes,
        maxBytes: cap,
        expectedTfdt: layout.expectedTfdt(k),
        timescale: layout.facts.timescale,
        extinfUs: layout.durationUs(k),
        trackId: layout.facts.trackId,
      );
    } on FlatRefusal catch (e) {
      _log.info('hls segment refused ${e.kind.name} (${site.installId})');
      return SegmentCut(badAnswer());
    } on Object catch (e) {
      // The bytes are untrusted: a malformed box must refuse, not crash.
      _log.warning('hls segment check failed (${e.runtimeType})');
      return SegmentCut(badAnswer());
    }
    final length = checked.bytes.length;
    if (_served[k] != 0 && _served[k] != length) {
      _log.info('hls segment changed length (${site.installId})');
      return SegmentCut(badAnswer());
    }
    _served[k] = length;
    if (checked.driftMs > 100) {
      _log.info('hls segment drift ${checked.driftMs} ms (${site.installId})');
    }
    return SegmentOk(checked.bytes);
  }
}
