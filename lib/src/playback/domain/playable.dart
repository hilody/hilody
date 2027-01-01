import '../../extension/domain/local_copies.dart';
import '../../media/domain/track_id.dart';
import 'remote_origin.dart';

/// Why a track cannot be played from this device.
enum UnplayableReason {
  /// The file was not found by the last complete scan.
  missing,

  /// The user took the track out of the library.
  hidden,

  /// A remote or plugin track with no remote playback in this build.
  remote,

  /// A track inside a CUE sheet (not playable in this version).
  cue,

  /// Its source has no enabled mount on this device.
  noMount,

  /// Its source was removed.
  removedSource,

  /// No such track.
  unknownTrack,

  /// Its plugin is no longer installed, or the install generation changed.
  sourceRemoved,

  /// The free edition does not play it; it needs Hilody Pro.
  proLocked,

  /// This build has no such cloud source.
  sourceNotRegistered,

  /// The cloud source needs Hilody Pro.
  sourceLocked,

  /// No network and no file on this device. The player's own: no resolver
  /// answers it.
  offline,
}

/// What the engine may be given for one track.
sealed class Playable {
  const Playable();
}

/// A local file, with the duration the library knows.
class LocalFile extends Playable {
  const LocalFile(this.path, this.durationMs);

  final String path;
  final int? durationMs;

  @override
  bool operator ==(Object other) =>
      other is LocalFile &&
      other.runtimeType == runtimeType &&
      other.path == path &&
      other.durationMs == durationMs;

  @override
  int get hashCode => Object.hash(path, durationMs);

  @override
  String toString() => 'LocalFile($path)';
}

/// The complete local copy of a remote track. It plays like any local file,
/// but the app owns it: the engine pins [format], and a failed open falls back
/// to the stream.
final class LocalCopy extends LocalFile {
  const LocalCopy(
    super.path,
    super.durationMs, {
    required this.trackId,
    required this.file,
  });

  final int trackId;

  /// The keeper's entry this answer was made from.
  final LocalCopyFile file;

  String get format => file.format;

  @override
  bool operator ==(Object other) =>
      super == other &&
      other is LocalCopy &&
      other.trackId == trackId &&
      identical(other.file, file);

  @override
  int get hashCode => Object.hash(path, durationMs, trackId);

  @override
  String toString() => 'LocalCopy($path)';
}

/// A stream the app's own loopback proxy serves; [origin] identifies the source
/// and [sourceName] is its display name (the only name a notice may show).
class RemoteStream extends Playable {
  const RemoteStream(
    this.uri,
    this.durationMs, {
    String? installId,
    RemoteOrigin? origin,
    required this.sourceName,
    this.cached = false,
    this.songId,
  }) : assert((origin == null) != (installId == null)),
       _origin = origin,
       _installId = installId;

  final Uri uri;
  final int? durationMs;
  // Keep const construction for callers that already have a plugin id.
  final String? _installId;
  final RemoteOrigin? _origin;
  RemoteOrigin get origin => _origin ?? PluginOrigin(_installId!);
  String get installId => (origin as PluginOrigin).installId;
  final String sourceName;

  /// The whole song is stored on this device, so it plays without the
  /// network. Not part of the identity: it is the same stream either way.
  final bool cached;

  /// A plugin's own id of the song; not part of the identity either.
  final String? songId;

  @override
  bool operator ==(Object other) =>
      other is RemoteStream &&
      other.uri == uri &&
      other.durationMs == durationMs &&
      other.origin == origin &&
      other.sourceName == sourceName;

  @override
  int get hashCode => Object.hash(uri, durationMs, origin, sourceName);

  // The uri holds a token: never print it.
  @override
  String toString() => 'RemoteStream($origin)';
}

class Unplayable extends Playable {
  const Unplayable(this.reason, {this.origin, this.sourceName});

  final UnplayableReason reason;
  final RemoteOrigin? origin;

  /// Words only, not part of the identity: the name of [origin]'s account.
  final String? sourceName;

  @override
  bool operator ==(Object other) =>
      other is Unplayable && other.reason == reason && other.origin == origin;

  @override
  int get hashCode => Object.hash(reason, origin);

  @override
  String toString() =>
      origin == null ? 'Unplayable($reason)' : 'Unplayable($reason, $origin)';
}

/// Turns track ids into files. Ids missing from the result were not asked.
abstract interface class PlayableResolver {
  /// One entry per distinct id of [ids]; an id without a track is
  /// `Unplayable(unknownTrack)`.
  Future<Map<TrackId, Playable>> resolve(List<TrackId> ids);
}
