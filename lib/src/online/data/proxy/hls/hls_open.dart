import 'package:logging/logging.dart';

import '../../../../foundation/result.dart';
import '../../../../plugins/data/net/plugin_http.dart';
import '../../../../foundation/async/cancel_token.dart';
import '../../../domain/contract/stream_answer.dart';
import '../../../domain/hls/hls_models.dart' show HlsInitSection, HlsKey;
import '../../../domain/hls/hls_refusal.dart';
import '../install_view.dart';
import '../../../../playback/data/stream_proxy/proxy_limits.dart';
import '../upstream_chunk.dart' show UpstreamTarget;
import '../upstream_fetch.dart' show UpstreamResult;
import 'flat_layout.dart';
import 'flat_refusal.dart';
import 'fmp4_init_check.dart';
import 'hls_failure.dart';
import 'hls_fetch.dart';
import 'hls_flat_rules.dart';
import 'hls_media_load.dart';
import 'hls_timing.dart';

final _log = Logger('online.proxy');

/// An opened HLS stream: everything the serving side needs, immutable (a
/// refresh replaces it whole). Holds no bytes but the layout header.
class HlsFlat {
  HlsFlat({
    required this.layout,
    required List<Uri> segmentUris,
    required this.origin,
    required this.headerOrigin,
    required this.mediaSequence,
    this.key,
  }) : segmentUris = List.unmodifiable(segmentUris);

  final FlatLayout layout;

  /// One absolute URI per layout slot.
  final List<Uri> segmentUris;

  /// The stream URL the open started from and the headers its segments and
  /// keys are requested with (already cut when the playlist left the origin).
  final UpstreamTarget origin;

  /// The origin plugin headers are meant for; others get the allow-list.
  final String headerOrigin;

  /// `EXT-X-MEDIA-SEQUENCE` of the first segment.
  final int mediaSequence;

  /// The single `AES-128` key in force for every segment, or null when clear.
  final HlsKey? key;

  /// Never prints a URI: they can carry credentials.
  @override
  String toString() => 'HlsFlat(${segmentUris.length} segments)';
}

/// The flat stream or the failure to record (null: cancelled).
typedef HlsOpenResult = UpstreamResult<HlsFlat>;

/// Opens the HLS stream of [answer] into an [HlsFlat]: playlist chain, flat
/// rules, init segment, layout. Every step takes at most `left()` and stops
/// at once when [cancel] fires. Nothing is thrown. Every URI derived from
/// `answer.url` is judged here.
Future<HlsOpenResult> openHls(
  StreamAnswer answer,
  InstallView view, {
  required PluginHttpClient client,
  required ProxyLimits limits,
  required DateTime Function() clock,
  required CancelToken cancel,
  required Duration Function() left,
  void Function()? onNoStore,
}) async {
  final site = view.site;
  final started = Stopwatch()..start();
  final loaded = await loadHlsMedia(
    answer,
    view,
    client: client,
    limits: limits,
    clock: clock,
    cancel: cancel,
    left: left,
    onNoStore: onNoStore,
  );
  final LoadedMedia load;
  switch (loaded) {
    case Err(:final error):
      return Err(error);
    case Ok(:final value):
      load = value;
  }
  final ({HlsInitSection init, HlsKey? key}) flat;
  try {
    flat = checkFlatRules(load.media, hasGap: load.hasGap);
  } on HlsRefusal catch (e) {
    return Err(failureOfHlsRefusal(e.kind, site));
  }
  final budget = left();
  if (cancel.isCancelled) return const Err(null);
  if (budget <= Duration.zero) return Err(failureOfHlsTimeout(site));
  final initTimer = Stopwatch()..start();
  final got = await fetchWhole(
    flat.init.uri,
    load.headers,
    headerOrigin: answer.url.origin,
    site: site,
    client: client,
    limits: limits,
    cap: limits.maxInitBytes,
    deadline: budget,
    cancel: cancel,
    onNoStore: onNoStore,
  );
  if (got is! WholeOk) {
    return Err(
      failureOfWhole(got, 'init', site, clock, took: initTimer.elapsed),
    );
  }
  logHlsTiming('init', initTimer.elapsedMilliseconds);
  if (cancel.isCancelled) return const Err(null);
  final segments = load.media.segments;
  final FlatLayout layout;
  try {
    layout = FlatLayout.build(checkInit(got.bytes), [
      for (final s in segments) s.duration.inMicroseconds,
    ]);
  } on FlatRefusal catch (e) {
    return Err(failureOfFlatRefusal(e.kind, site));
  } on Object catch (e) {
    // The init bytes are untrusted: a malformed box must refuse, not crash.
    _log.warning('hls init check failed (${e.runtimeType})');
    return Err(failureOfFlatRefusal(FlatRefusalKind.invalid, site));
  }
  _log.info(
    'hls open ${started.elapsedMilliseconds} ms, ${segments.length} segments '
    '(${site.installId})',
  );
  return Ok(
    HlsFlat(
      layout: layout,
      segmentUris: [for (final s in segments) s.uri],
      origin: UpstreamTarget(answer.url, load.headers),
      headerOrigin: answer.url.origin,
      mediaSequence: load.media.mediaSequence,
      key: flat.key,
    ),
  );
}
