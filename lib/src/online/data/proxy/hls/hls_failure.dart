import 'package:logging/logging.dart';

import '../../../domain/hls/hls_refusal.dart';
import '../../../../playback/domain/remote_playback.dart';
import '../../../../playback/data/stream_proxy/proxy_refusal.dart';
import '../remote_failure_map.dart';
import '../upstream_judge.dart';
import 'flat_refusal.dart';
import 'hls_whole_result.dart';

final _log = Logger('online.proxy');

/// The failure of a playlist [kind] the open refuses. `blockedHost` keeps its
/// own notice, everything else is an unsupported format. Logs the kind and
/// the install id, never a URL, host or header.
RemoteFailure failureOfHlsRefusal(HlsRefusalKind kind, UpstreamSite site) {
  _log.info('hls refused playlist ${kind.name} (${site.installId})');
  return failureOfRefusal(
    kind == HlsRefusalKind.blockedHost
        ? ProxyRefusal.blockedHost
        : ProxyRefusal.formatUnsupported,
    installId: site.installId,
    sourceName: site.sourceName,
  );
}

/// The failure of a flat-layout check [kind]: always an unsupported format.
RemoteFailure failureOfFlatRefusal(FlatRefusalKind kind, UpstreamSite site) {
  _log.info('hls refused flat ${kind.name} (${site.installId})');
  return failureOfRefusal(
    ProxyRefusal.formatUnsupported,
    installId: site.installId,
    sourceName: site.sourceName,
  );
}

/// The failure to record for a fetch that did not return bytes, or null when
/// the caller cancelled. [step] (`playlist`, `media`, `init`) only names the
/// log line; [took] is how long the step ran. Must not be called with a [WholeOk].
RemoteFailure? failureOfWhole(
  WholeResult result,
  String step,
  UpstreamSite site,
  DateTime Function() clock, {
  Duration? took,
}) {
  switch (result) {
    case WholeStatus(:final status, :final retryAfter):
      _log.info('hls $step http-$status (${site.installId})');
      return failureOfStatus(
        status,
        installId: site.installId,
        sourceName: site.sourceName,
        now: clock(),
        retryAfter: retryAfter,
      );
    case WholeTooLarge():
      _log.info('hls refused tooLarge at $step (${site.installId})');
      return failureOfRefusal(
        ProxyRefusal.formatUnsupported,
        installId: site.installId,
        sourceName: site.sourceName,
      );
    case WholeFailed(:final failure):
      // Kind, code and time only (about 0 ms: lookup or refusal; seconds:
      // connect timeout): never a URL or host. A cancel is no failure.
      if (failure != null) {
        _log.info(
          'hls $step failed ${failure.kind.name}'
          '${failure.code == null ? '' : ' ${failure.code}'}'
          '${took == null ? '' : ' after ${took.inMilliseconds} ms'} '
          '(${site.installId})',
        );
      }
      return failure;
    case WholeOk():
      throw StateError('no failure in a successful fetch');
  }
}

/// The open ran out of its time before a step could start.
RemoteFailure failureOfHlsTimeout(UpstreamSite site) {
  _log.info('hls open timeout (${site.installId})');
  return failureOfRefusal(
    ProxyRefusal.timeout,
    installId: site.installId,
    sourceName: site.sourceName,
  );
}
