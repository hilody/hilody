import '../../media/domain/track_id.dart';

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
      other.path == path &&
      other.durationMs == durationMs;

  @override
  int get hashCode => Object.hash(path, durationMs);

  @override
  String toString() => 'LocalFile($path)';
}

/// A stream the app's own loopback proxy serves; [installId] names the plugin
/// and [sourceName] is its display name (the only name a notice may show).
class RemoteStream extends Playable {
  const RemoteStream(
    this.uri,
    this.durationMs, {
    required this.installId,
    required this.sourceName,
  });

  final Uri uri;
  final int? durationMs;
  final String installId;
  final String sourceName;

  @override
  bool operator ==(Object other) =>
      other is RemoteStream &&
      other.uri == uri &&
      other.durationMs == durationMs &&
      other.installId == installId &&
      other.sourceName == sourceName;

  @override
  int get hashCode => Object.hash(uri, durationMs, installId, sourceName);

  // The uri holds a token: never print it.
  @override
  String toString() => 'RemoteStream($installId)';
}

class Unplayable extends Playable {
  const Unplayable(this.reason);

  final UnplayableReason reason;

  @override
  bool operator ==(Object other) =>
      other is Unplayable && other.reason == reason;

  @override
  int get hashCode => reason.hashCode;

  @override
  String toString() => 'Unplayable($reason)';
}

/// Turns track ids into files. Ids missing from the result were not asked.
abstract interface class PlayableResolver {
  /// One entry per distinct id of [ids]; an id without a track is
  /// `Unplayable(unknownTrack)`.
  Future<Map<TrackId, Playable>> resolve(List<TrackId> ids);
}
