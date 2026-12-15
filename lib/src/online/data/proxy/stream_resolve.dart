import 'package:logging/logging.dart';

import '../../../playback/data/remote_open_coordinator.dart' show OpenClock;
import '../../../playback/domain/remote_playback.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/contract/stream_answer.dart';
import '../../domain/failure/online_failure.dart';
import '../run/streaming_run_client.dart';
import 'install_view.dart';
import '../../../playback/data/stream_proxy/proxy_refusal.dart';
import 'remote_failure_map.dart';
import 'upstream_judge.dart';

final _log = Logger('online.proxy');

sealed class ResolveResult {
  const ResolveResult();
}

/// A playable answer whose url the install may request.
final class ResolvedStream extends ResolveResult {
  const ResolvedStream(this.answer);

  final StreamAnswer answer;
}

/// The caller cancelled the run: nothing is recorded.
final class ResolveAbandoned extends ResolveResult {
  const ResolveAbandoned();
}

final class ResolveFailed extends ResolveResult {
  const ResolveFailed(this.failure);

  final RemoteFailure failure;
}

/// Runs `stream.js` of [view] for [itemId] and maps the outcome. The run is
/// cancelled when [deadline] passes (busy `timeout`) or when [cancel] is.
/// [fresh] asks the plugin to skip its cached answer (a stale signed URL).
/// [urgent] false is a background run; [queueWait] bounds the wait for the
/// install's turn (default: the client's).
Future<ResolveResult> resolveStream(
  StreamingRunClient client,
  InstallView view,
  String itemId, {
  required RunCancel cancel,
  required Duration deadline,
  required OpenClock clock,
  bool fresh = false,
  bool urgent = true,
  Duration? queueWait,
}) async {
  RemoteFailure refusal(ProxyRefusal why) =>
      failureOfRefusal(why, installId: view.installId, sourceName: view.name);
  if (deadline <= Duration.zero) {
    return ResolveFailed(refusal(ProxyRefusal.timeout));
  }
  var timedOut = false;
  final timer = clock.timer(deadline, () {
    timedOut = true;
    cancel.cancel();
  });
  final OnlineResult<StreamRead> result;
  try {
    result = await client.stream(
      view.installId,
      itemId,
      fresh: fresh,
      cancel: cancel,
      urgent: urgent,
      maxWait: queueWait,
    );
  } on Object catch (e) {
    _log.warning('A stream run threw (${e.runtimeType})');
    return ResolveFailed(
      failureOfOnline(
        const OnlineFailure(OnlineFailureKind.internal),
        installId: view.installId,
        sourceName: view.name,
        now: clock.now(),
      ),
    );
  } finally {
    timer.cancel();
  }
  if (timedOut) return ResolveFailed(refusal(ProxyRefusal.timeout));
  return switch (result) {
    OnlineOk(value: StreamPlayable(:final answer)) =>
      judgeUpstreamUrl(answer.url.toString(), view.site) == null
          ? ResolveFailed(refusal(ProxyRefusal.blockedHost))
          : ResolvedStream(answer),
    OnlineOk() => ResolveFailed(refusal(ProxyRefusal.formatUnsupported)),
    OnlineFailed(:final failure) => ResolveFailed(
      failureOfOnline(
        failure,
        installId: view.installId,
        sourceName: view.name,
        now: clock.now(),
      ),
    ),
    OnlineAbandoned() => const ResolveAbandoned(),
  };
}
