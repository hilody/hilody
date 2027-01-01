import 'playable.dart';
import 'playback_notice.dart';
import 'remote_origin.dart';

/// The track a remote row points at (columns of `tracks` + `sources`).
class RemoteTrackRef {
  const RemoteTrackRef({
    required this.sourceId,
    String? installId,
    RemoteOrigin? origin,
    required this.account,
    required this.locator,
    required this.durationMs,
    this.trackId,
    this.sizeBytes,
    this.revision,
  }) : assert((origin == null) != (installId == null)),
       _origin = origin,
       _installId = installId;

  final int sourceId;

  /// Optional database track id supplied for cloud origins so `urlFor` can
  /// build a track-id loopback URL without repeating a SQL lookup.
  final int? trackId;

  /// The file as the row describes it, to tell an outdated stored copy without
  /// another query. Not part of which track is meant, so not of [==].
  final int? sizeBytes;
  final String? revision;

  // Keep const construction for callers that already have a plugin id.
  final String? _installId;
  final RemoteOrigin? _origin;
  RemoteOrigin get origin => _origin ?? PluginOrigin(_installId!);
  String get installId => (origin as PluginOrigin).installId;
  String? get sourceKind => switch (origin) {
    CloudOrigin(:final kind) => kind,
    PluginOrigin() => 'plugin',
  };
  final String? account;
  final String locator;
  final int? durationMs;

  @override
  bool operator ==(Object other) =>
      other is RemoteTrackRef &&
      other.sourceId == sourceId &&
      other.origin == origin &&
      other.account == account &&
      other.locator == locator &&
      other.durationMs == durationMs &&
      other.trackId == trackId;

  @override
  int get hashCode =>
      Object.hash(sourceId, origin, account, locator, durationMs, trackId);

  @override
  String toString() => 'RemoteTrackRef($sourceId, $origin)';
}

/// Per-file options for a URL this app handed out. The engine adds the fixed
/// `protocol_whitelist=[none]`; only [format] comes from the port.
class RemoteOpenOptions {
  const RemoteOpenOptions(this.format);

  final String format;
}

/// How far a failure reaches.
enum RemoteFailureClass {
  /// Only this entry is affected; the queue moves on.
  track,

  /// The whole source is affected; playback pauses.
  source,

  /// The device is offline; playback pauses.
  network,
}

enum RemoteFailureKind {
  track(RemoteFailureClass.track),
  sourceRemoved(RemoteFailureClass.track),
  proLocked(RemoteFailureClass.track),
  authRequired(RemoteFailureClass.source),
  needsConfig(RemoteFailureClass.source),
  rateLimited(RemoteFailureClass.source),
  busy(RemoteFailureClass.source),
  offline(RemoteFailureClass.network);

  const RemoteFailureKind(this.failureClass);

  final RemoteFailureClass failureClass;
}

/// A recorded failure of one stream URL.
class RemoteFailure {
  const RemoteFailure(
    this.kind, {
    String? installId,
    RemoteOrigin? origin,
    required this.sourceName,
    this.code,
    this.cause,
    this.until,
    this.pauseLength,
  }) : assert((origin == null) != (installId == null)),
       _origin = origin,
       _installId = installId;

  final RemoteFailureKind kind;
  // Keep const construction for callers that already have a plugin id.
  final String? _installId;
  final RemoteOrigin? _origin;
  RemoteOrigin get origin => _origin ?? PluginOrigin(_installId!);
  String get installId => (origin as PluginOrigin).installId;
  final String sourceName;

  /// Short code for a track failure notice (never a URL or host).
  final String? code;

  /// Track kinds only.
  final RemoteFailureCause? cause;

  /// [RemoteFailureKind.rateLimited]: wall-clock end of the plugin pause.
  final DateTime? until;

  /// [RemoteFailureKind.rateLimited]: the whole pause, for the sentence.
  final Duration? pauseLength;

  RemoteFailureClass get failureClass => kind.failureClass;
}

/// Playback of tracks of installed plugins. Overridden once by the online
/// module; app-lifetime (never rebuilt).
abstract interface class RemotePlayback {
  /// In memory and fast: a [RemoteStream] or `Unplayable(remote |
  /// sourceRemoved | proLocked)`. Starts no run.
  Future<Playable> urlFor(RemoteTrackRef ref);

  /// Resolves the stream and sniffs its first bytes; re-checks installed,
  /// unlocked and install generation now. Null = refused, failure recorded
  /// first. When [abandoned] completes the engine gave up: stop the work and
  /// never serve this URL's playthrough.
  Future<RemoteOpenOptions?> openOptionsFor(
    Uri uri, {
    required Future<void> abandoned,
  });

  /// Last recorded failure of [uri], from memory.
  Future<RemoteFailure?> failureOf(Uri uri);

  /// "This stream got nothing from upstream and cannot reach the network":
  /// an offline failure once that has held for a few seconds, else null. In
  /// memory, no request; reads the live stream, never the failure record.
  RemoteFailure? startLost(Uri uri);

  /// Warms the next stream.
  void prepare(Uri uri);

  /// Asked after [uri] failed: true when the stored copy it played from is to
  /// blame. The copy is then dropped and [uri] forgotten, so loading it again
  /// gets upstream and a second failure answers false. In memory, no wait.
  bool dropCached(Uri uri);
}

/// Today's behaviour: remote tracks cannot play.
class NoRemotePlayback implements RemotePlayback {
  const NoRemotePlayback();

  @override
  Future<Playable> urlFor(RemoteTrackRef ref) async =>
      const Unplayable(UnplayableReason.remote);

  @override
  Future<RemoteOpenOptions?> openOptionsFor(
    Uri uri, {
    required Future<void> abandoned,
  }) async => null;

  @override
  Future<RemoteFailure?> failureOf(Uri uri) async => null;

  @override
  RemoteFailure? startLost(Uri uri) => null;

  @override
  void prepare(Uri uri) {}

  @override
  bool dropCached(Uri uri) => false;
}
