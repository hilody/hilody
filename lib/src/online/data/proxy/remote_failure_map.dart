import '../../../playback/domain/playback_notice.dart';
import '../../../playback/domain/remote_playback.dart';
import '../../../plugins/data/net/plugin_http.dart';
import '../../../plugins/domain/net/plugin_fetch_rules.dart';
import '../../domain/failure/online_failure.dart';
import '../../../playback/data/stream_proxy/proxy_refusal.dart';

final _scriptFailures = Expando<bool>('scriptFailure');

/// True for a failure [failureOfOnline] made: a plugin call failed, and the
/// runner already logged it.
bool isScriptFailure(RemoteFailure f) => _scriptFailures[f] ?? false;

/// The failure of a plugin call (resolve, run).
RemoteFailure failureOfOnline(
  OnlineFailure failure, {
  required String installId,
  required String sourceName,
  required DateTime now,
}) {
  final made = _failureOfOnline(
    failure,
    installId: installId,
    sourceName: sourceName,
    now: now,
  );
  _scriptFailures[made] = true;
  return made;
}

RemoteFailure _failureOfOnline(
  OnlineFailure failure, {
  required String installId,
  required String sourceName,
  required DateTime now,
}) {
  RemoteFailure track(RemoteFailureCause cause, [String? code]) =>
      trackFailure(installId, sourceName, cause, code);
  RemoteFailure plain(RemoteFailureKind kind) =>
      plainFailure(kind, installId, sourceName);
  return switch (failure.kind) {
    OnlineFailureKind.gone => track(RemoteFailureCause.gone),
    OnlineFailureKind.unsupported => track(
      RemoteFailureCause.formatUnsupported,
      codeFormatUnsupported,
    ),
    OnlineFailureKind.restricted => track(RemoteFailureCause.restricted),
    OnlineFailureKind.live => track(RemoteFailureCause.live),
    OnlineFailureKind.invalidOutput ||
    OnlineFailureKind.noScript => track(RemoteFailureCause.other),
    OnlineFailureKind.blockedHost => track(
      RemoteFailureCause.linkRefused,
      codeBlockedHost,
    ),
    OnlineFailureKind.insecure => track(RemoteFailureCause.insecure, codeTls),
    OnlineFailureKind.pluginMissing => plain(RemoteFailureKind.sourceRemoved),
    OnlineFailureKind.rateLimited => _rateLimited(
      installId,
      sourceName,
      failure.retryAfter ?? defaultRetryAfter,
      now,
    ),
    OnlineFailureKind.paused => _paused(installId, sourceName, failure, now),
    OnlineFailureKind.needsConfig => plain(RemoteFailureKind.needsConfig),
    OnlineFailureKind.authRequired ||
    OnlineFailureKind.authFailed => plain(RemoteFailureKind.authRequired),
    OnlineFailureKind.busy ||
    OnlineFailureKind.timeout ||
    OnlineFailureKind.pluginChanged ||
    OnlineFailureKind.server ||
    OnlineFailureKind.internal => plain(RemoteFailureKind.busy),
    OnlineFailureKind.network => plain(RemoteFailureKind.offline),
  };
}

RemoteFailure _rateLimited(
  String installId,
  String sourceName,
  Duration wait,
  DateTime now,
) => RemoteFailure(
  RemoteFailureKind.rateLimited,
  installId: installId,
  sourceName: sourceName,
  until: now.add(wait),
  pauseLength: wait,
);

RemoteFailure _paused(
  String installId,
  String sourceName,
  OnlineFailure failure,
  DateTime now,
) {
  final until = failure.until ?? now.add(defaultRetryAfter);
  final left = until.difference(now);
  const floor = Duration(seconds: 1);
  return RemoteFailure(
    RemoteFailureKind.rateLimited,
    installId: installId,
    sourceName: sourceName,
    until: until,
    pauseLength: left < floor ? floor : left,
  );
}

/// The failure of an upstream HTTP exchange that never got a status. Null
/// for [PluginHttpFailure.cancelled]: the proxy or the engine cancelled it,
/// nothing is recorded. A [PluginHttpFailure.timeout] is busy (a socket
/// connected, no head or body came in time); [onHop] is true while following
/// a redirect.
RemoteFailure? failureOfHttp(
  PluginHttpFailure failure, {
  required String installId,
  required String sourceName,
  bool onHop = false,
}) => switch (failure) {
  PluginHttpFailure.cancelled => null,
  PluginHttpFailure.network => plainFailure(
    RemoteFailureKind.offline,
    installId,
    sourceName,
  ),
  // One host's certificate, not the device's network: the queue moves on.
  PluginHttpFailure.tls => trackFailure(
    installId,
    sourceName,
    RemoteFailureCause.insecure,
    codeTls,
  ),
  PluginHttpFailure.unreachable => plainFailure(
    RemoteFailureKind.offline,
    installId,
    sourceName,
    codeUnreachable,
  ),
  PluginHttpFailure.connectTimeout => plainFailure(
    RemoteFailureKind.offline,
    installId,
    sourceName,
  ),
  PluginHttpFailure.timeout => plainFailure(
    RemoteFailureKind.busy,
    installId,
    sourceName,
    codeTimeout,
  ),
  PluginHttpFailure.blockedAddress => trackFailure(
    installId,
    sourceName,
    RemoteFailureCause.linkRefused,
    onHop ? codeRedirectAddress : codeBlockedAddress,
  ),
  PluginHttpFailure.tooLarge => trackFailure(
    installId,
    sourceName,
    RemoteFailureCause.other,
    codeBadAnswer,
  ),
};

/// The failure of an upstream answer with an unusable [status].
/// [retryAfter] is the raw `Retry-After` header of a 429.
RemoteFailure failureOfStatus(
  int status, {
  required String installId,
  required String sourceName,
  required DateTime now,
  String? retryAfter,
}) {
  if (status == 429) {
    return _rateLimited(
      installId,
      sourceName,
      parseRetryAfter(retryAfter, now: now),
      now,
    );
  }
  if (status < 400) {
    return failureOfRefusal(
      ProxyRefusal.badAnswer,
      installId: installId,
      sourceName: sourceName,
    );
  }
  return trackFailure(
    installId,
    sourceName,
    status == 404 || status == 410
        ? RemoteFailureCause.gone
        : RemoteFailureCause.other,
    codeHttp(status),
  );
}
