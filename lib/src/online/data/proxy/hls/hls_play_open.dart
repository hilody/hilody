import 'dart:async';

import 'package:logging/logging.dart';

import '../../../../foundation/result.dart';
import '../../../../playback/data/remote_open_coordinator.dart' show OpenClock;
import '../../../../plugins/data/net/plugin_http.dart';
import '../install_view.dart';
import '../plugin_playthrough.dart';
import '../../../../playback/data/stream_proxy/proxy_limits.dart';
import '../../../../playback/data/stream_proxy/proxy_refusal.dart';
import 'fmp4_init_check.dart';
import 'hls_open.dart';
import 'hls_segment_fetch.dart';
import 'hls_segment_store.dart';
import 'hls_timing.dart' show logHlsTiming;
import 'mp4_boxes.dart';

final _log = Logger('online.proxy');

/// The shared open of an HLS answer: playlists, init and layout, then [p]
/// serves the flat `mov` body (no head, no sniff). The answer was judged by
/// the resolve step (`judgeUpstreamUrl`, the `:443` rule).
Future<OpenOutcome> openHlsPlaythrough(
  Playthrough p,
  InstallView view, {
  required InstallLookup installs,
  required PluginHttpClient http,
  required ProxyLimits limits,
  required OpenClock clock,
  required Duration Function() left,
}) async {
  final result = await openHls(
    p.answer!,
    view,
    client: http,
    limits: limits,
    clock: clock.now,
    cancel: p.token,
    left: left,
  );
  switch (result) {
    case Err(:final error):
      return OpenFailed(p.token.isCancelled ? null : error);
    case Ok(:final value):
      if (p.token.isCancelled) return const OpenFailed(null);
      _logInit(value.layout.facts);
      final fetcher = SegmentFetcher(
        current: () {
          // The hosts of this moment: a plugin update applies from the next
          // segment on, a removed or reinstalled one ends it.
          final live = installs.view(p.installId);
          return (
            flat: p.hls!,
            gen: p.answerGen,
            site: live != null && live.installedAt == p.gen ? live.site : null,
          );
        },
        refusal: (why) => failureOfRefusal(
          why,
          installId: p.installId,
          sourceName: installs.nameOf(p.installId) ?? view.name,
        ),
        client: http,
        limits: limits,
        clock: clock,
      );
      p.format = 'mov';
      p.total = value.layout.total;
      p.hls = value;
      p.segments = SegmentStore(
        fetcher.fetch,
        limits,
        p.token,
        onThrow: fetcher.thrown,
        onFetched: p.noteFetched,
        cuts: () => p.cuts,
      );
      // Segment 0 starts now, not when mpv sends its first GET: a next entry
      // is opened minutes ahead but mpv only reaches it as the current one
      // ends, and a slow link needs seconds for the first segment (2-4.5 s on
      // the phone), which would be a gap. A GET at 0 joins this fetch.
      final prefetchClock = Stopwatch()..start();
      unawaited(
        p.segments!.prefetch(0)?.then((r) {
          if (r is SegmentOk) {
            logHlsTiming(
              'segment 0 prefetched',
              prefetchClock.elapsedMilliseconds,
            );
          }
        }),
      );
      return const OpenDone();
  }
}

/// Box types of the init (types only, no bytes), so a real stream that leaves
/// the allow-list shows what it holds.
void _logInit(InitFacts facts) {
  try {
    final moov = [
      for (final b in readBoxes(facts.header, 0, facts.header.length))
        if (b.type == 'moov') ...childrenOf(facts.header, b),
    ];
    _log.info(
      'hls init boxes ${facts.topLevelTypes.join(',')} / '
      'moov ${[for (final b in moov) b.type].join(',')}',
    );
  } on Object catch (e) {
    _log.fine('hls init box log failed (${e.runtimeType})');
  }
}
