import '../../domain/playback_notice.dart';
import '../../domain/remote_origin.dart';
import '../../domain/remote_playback.dart';

/// Codes of a track failure notice. Fixed strings, never data.
const codeBadAnswer = 'bad-answer';
const codeBlockedHost = 'blocked-host';
const codeBlockedAddress = 'blocked-address';
const codeRedirectBlocked = 'redirect-blocked';
const codeRedirectAddress = 'redirect-address';
const codeTimeout = 'timeout';

/// The secure connection to the host was refused.
const codeTls = 'tls';

/// Offline, and the network cannot be reached at all (no route, or the name
/// lookup failed): what `startLost` reports.
const codeUnreachable = 'unreachable';
const codeFormatUnsupported = 'format-unsupported';
const codeStall = 'stall';
const codeSizeChanged = 'size-changed';
const codeSeekUnsupported = 'seek-unsupported';
const codeRangeIgnored = 'range-ignored';
const codeHeadChanged = 'head-changed';

/// `http-<status>`.
String codeHttp(int status) => 'http-$status';

/// A failure the proxy meets that no plugin or HTTP value describes.
sealed class StreamRefusal {}

/// Only openers that accept full GETs can refuse a seek this way.
enum SequentialRefusal implements StreamRefusal { seekUnsupported }

enum ProxyRefusal implements StreamRefusal {
  /// The sniff refused the bytes, or the stream is HLS / unplayable.
  formatUnsupported,

  /// The stream URL was refused by the judge.
  blockedHost,

  /// A redirect target was refused by the judge.
  redirectBlocked,

  /// Too many redirects, no or bad Location, encoded body, unknown size, bad
  /// Content-Range, wrong start, a chunk below the minimum progress, the
  /// request budget spent.
  badAnswer,

  /// A body read stayed idle past the stall limit (busy, not shown).
  stall,

  /// A later chunk reports another total than the sniffed file (the splice
  /// guard).
  sizeChanged,

  /// A 200 answered a ranged request: the upstream ignores ranges.
  rangeIgnored,

  /// The head fetched again differs from the sniffed one.
  headChanged,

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
  StreamRefusal refusal, {
  String? installId,
  RemoteOrigin? origin,
  required String sourceName,
}) {
  final owner = origin ?? PluginOrigin(installId!);
  RemoteFailure track(RemoteFailureCause cause, String code) => RemoteFailure(
    RemoteFailureKind.track,
    origin: owner,
    sourceName: sourceName,
    cause: cause,
    code: code,
  );
  RemoteFailure plain(RemoteFailureKind kind, [String? code]) =>
      RemoteFailure(kind, origin: owner, sourceName: sourceName, code: code);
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
    ProxyRefusal.sizeChanged => track(
      RemoteFailureCause.other,
      codeSizeChanged,
    ),
    SequentialRefusal.seekUnsupported => track(
      RemoteFailureCause.other,
      codeSeekUnsupported,
    ),
    ProxyRefusal.rangeIgnored => track(
      RemoteFailureCause.other,
      codeRangeIgnored,
    ),
    ProxyRefusal.headChanged => track(
      RemoteFailureCause.other,
      codeHeadChanged,
    ),
    ProxyRefusal.stall => plain(RemoteFailureKind.busy, codeStall),
    ProxyRefusal.timeout => plain(RemoteFailureKind.busy, codeTimeout),
    ProxyRefusal.gateUnavailable ||
    ProxyRefusal.serverDown => plain(RemoteFailureKind.busy),
    ProxyRefusal.sourceRemoved => plain(RemoteFailureKind.sourceRemoved),
    ProxyRefusal.proLocked => plain(RemoteFailureKind.proLocked),
  };
}
