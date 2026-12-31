import 'package:logging/logging.dart';

import '../../../../foundation/result.dart';
import '../../../../playback/data/remote_open_coordinator.dart' show OpenClock;
import '../../../../playback/domain/remote_playback.dart' show RemoteFailure;
import '../../../../plugins/data/net/plugin_http.dart';
import '../../../domain/contract/stream_answer.dart' show StreamContainer;
import '../../../../playback/data/stream_proxy/attempt.dart';
import '../../../../playback/data/stream_proxy/network_wake.dart';
import '../plugin_playthrough.dart';
import '../../../../playback/data/stream_proxy/proxy_limits.dart';
import '../../../../playback/data/stream_proxy/proxy_refusal.dart';
import '../../../../playback/data/stream_proxy/recover_action.dart';
import '../../../../playback/data/stream_proxy/reconnect_wait.dart';
import '../refresh_result.dart';
import 'hls_layout_match.dart';
import 'hls_open.dart';

final _log = Logger('online.proxy');

/// The HLS adopt: reloads the playlists and the init of the fresh answer and,
/// when the virtual file is the same, returns the swap of the whole [HlsFlat]
/// (links, headers and origin host travel together).
///
/// The answer itself is good, so a transient failure of the reload (offline,
/// a busy timeout, a 5xx) is tried again after the body's own backoff until
/// the deadline, without another plugin run. Another layout, or an answer
/// that is not HLS, is `size-changed`: this stream cannot go on with it.
RefreshAdopt adoptHls(
  Playthrough p, {
  required PluginHttpClient client,
  required ProxyLimits limits,
  required OpenClock clock,
  NetworkWake? wake,
}) => (answer, {required view, required deadline, required cancel}) async {
  Err<void Function(), RemoteFailure?> changed() {
    p.cacheSession?.abandon();
    return Err(
      failureOfRefusal(
        ProxyRefusal.sizeChanged,
        installId: p.installId,
        sourceName: view.name,
      ),
    );
  }

  if (answer.container != StreamContainer.hls) return changed();
  // One backoff per adopt run. A cancel ends a sleeping wait at once; the
  // wait leaves no timer or listener behind on any exit.
  final backoff = ReconnectWait(limits: limits, clock: clock, wake: wake);
  final unlink = cancel.listen(backoff.stop);
  try {
    for (;;) {
      final opened = await openHls(
        answer,
        view,
        client: client,
        limits: limits,
        clock: clock.now,
        cancel: cancel,
        left: () => deadline.difference(clock.now()),
        onNoStore: () => p.cacheSession?.forbid(),
      );
      switch (opened) {
        case Ok(:final value):
          if (cancel.isCancelled) return const Err(null);
          if (!sameFlatStream(p.hls!, value)) {
            _log.info('hls refresh layout changed (${p.installId})');
            return changed();
          }
          return Ok(() {
            p.answer = answer;
            p.hls = value;
          });
        case Err(:final error):
          if (error == null || cancel.isCancelled) return const Err(null);
          final retry =
              classifySetback(Setback(error, gen: p.answerGen)) ==
              RecoverAction.retry;
          final wait = backoff.next();
          // A wait that leaves no time to try again: report the failure
          // itself, not a bare timeout.
          if (!retry || deadline.difference(clock.now()) <= wait) {
            return Err(error);
          }
          _log.info(
            'hls reload retry ${backoff.attempt} ${error.code ?? error.kind.name} '
            '(${p.installId})',
          );
          await backoff.wait(deadline.difference(clock.now()));
          if (cancel.isCancelled) return const Err(null);
      }
    }
  } finally {
    unlink();
    backoff.stop();
  }
};
