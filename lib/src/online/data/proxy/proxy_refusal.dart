import '../../../playback/domain/playback_notice.dart';
import '../../../playback/domain/remote_playback.dart';
import 'lock_gate.dart' show GateAnswer;

/// Codes of a track failure notice. Fixed strings, never data.
const codeBadAnswer = 'bad-answer';
const codeBlockedHost = 'blocked-host';
const codeBlockedAddress = 'blocked-address';
const codeRedirectBlocked = 'redirect-blocked';
const codeRedirectAddress = 'redirect-address';
const codeTimeout = 'timeout';
const codeFormatUnsupported = 'format-unsupported';

/// `http-<status>`.
String codeHttp(int status) => 'http-$status';

/// A failure the proxy meets that no plugin or HTTP value describes.
enum ProxyRefusal {
  /// The sniff refused the bytes, or the stream is HLS / unplayable.
  formatUnsupported,

  /// The stream URL was refused by the judge.
  blockedHost,

  /// A redirect target was refused by the judge.
  redirectBlocked,

  /// Too many redirects, no or bad Location, encoded body, unknown size, bad
  /// Content-Range, wrong start, a 200 to a ranged request, a chunk below
  /// the minimum progress, the request budget spent.
  badAnswer,

  /// A stall after the head, the resolve or the open deadline.
  timeout,

  /// The lock gate errored or timed out.
  gateUnavailable,

  /// The loopback server died: its open bodies went with it.
  serverDown,

  /// The install is gone, or its generation changed.
  sourceRemoved,

  /// Streaming is locked (Free / Pro).
  proLocked,
}

/// Why the lock gate's [answer] refuses; null when the source is free.
ProxyRefusal? gateRefusal(GateAnswer answer) => switch (answer) {
  GateAnswer.free => null,
  GateAnswer.locked => ProxyRefusal.proLocked,
  GateAnswer.unknown => ProxyRefusal.gateUnavailable,
};

RemoteFailure trackFailure(
  String installId,
  String sourceName,
  RemoteFailureCause cause, [
  String? code,
]) => RemoteFailure(
  RemoteFailureKind.track,
  installId: installId,
  sourceName: sourceName,
  cause: cause,
  code: code,
);

RemoteFailure plainFailure(
  RemoteFailureKind kind,
  String installId,
  String sourceName, [
  String? code,
]) => RemoteFailure(
  kind,
  installId: installId,
  sourceName: sourceName,
  code: code,
);

/// The failure of a proxy-side refusal.
RemoteFailure failureOfRefusal(
  ProxyRefusal refusal, {
  required String installId,
  required String sourceName,
}) {
  RemoteFailure track(RemoteFailureCause cause, String code) =>
      trackFailure(installId, sourceName, cause, code);
  return switch (refusal) {
    ProxyRefusal.formatUnsupported => track(
      RemoteFailureCause.formatUnsupported,
      codeFormatUnsupported,
    ),
    ProxyRefusal.blockedHost => track(
      RemoteFailureCause.linkRefused,
      codeBlockedHost,
    ),
    ProxyRefusal.redirectBlocked => track(
      RemoteFailureCause.linkRefused,
      codeRedirectBlocked,
    ),
    ProxyRefusal.badAnswer => track(RemoteFailureCause.other, codeBadAnswer),
    ProxyRefusal.timeout => plainFailure(
      RemoteFailureKind.busy,
      installId,
      sourceName,
      codeTimeout,
    ),
    ProxyRefusal.gateUnavailable || ProxyRefusal.serverDown => plainFailure(
      RemoteFailureKind.busy,
      installId,
      sourceName,
    ),
    ProxyRefusal.sourceRemoved => plainFailure(
      RemoteFailureKind.sourceRemoved,
      installId,
      sourceName,
    ),
    ProxyRefusal.proLocked => plainFailure(
      RemoteFailureKind.proLocked,
      installId,
      sourceName,
    ),
  };
}
