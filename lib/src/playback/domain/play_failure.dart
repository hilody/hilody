import 'playback_notice.dart';

/// What kind of thing stopped a song from playing.
enum PlayFailureKind {
  fileMissing,
  fileUnreadable,
  gone,
  restricted,
  live,
  format,
  refused,
  busy,
  offline,

  /// Taken out of the library, or its folder was removed.
  removedFromLibrary,

  /// Its plugin is no longer installed.
  sourceRemoved,

  /// The free edition does not play this source.
  sourceLocked,

  /// Its cloud account needs Hilody Pro.
  accountLocked,

  /// This build cannot use its kind of cloud account.
  accountUnsupported,

  /// The system took the permission to read music files.
  noPermission,
}

/// Why a song could not play; [sourceName] is set for a song of a source.
final class PlayFailure {
  const PlayFailure(this.kind, {this.sourceName, this.code, this.cause});

  final PlayFailureKind kind;
  final String? sourceName;

  /// Short code such as `403` (never a URL or host).
  final String? code;

  /// The source's own reason; the words of a refusal depend on it.
  final RemoteFailureCause? cause;

  @override
  bool operator ==(Object other) =>
      other is PlayFailure &&
      other.kind == kind &&
      other.sourceName == sourceName &&
      other.code == code &&
      other.cause == cause;

  @override
  int get hashCode => Object.hash(kind, sourceName, code, cause);

  @override
  String toString() => 'PlayFailure(${kind.name}, $code)';
}
