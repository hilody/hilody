import '../../../foundation/async/cancel_token.dart';

/// Raw lyrics text fetched from a cloud account (Subsonic API or WebDAV `.lrc`).
final class LyricsText {
  const LyricsText(this.text, {this.fromSidecar = false});

  final String text;

  /// True for a WebDAV `.lrc` sidecar; false for Subsonic API lyrics.
  final bool fromSidecar;

  @override
  bool operator ==(Object other) =>
      other is LyricsText &&
      other.text == text &&
      other.fromSidecar == fromSidecar;

  @override
  int get hashCode => Object.hash(text, fromSidecar);
}

/// Fetches lyrics for a track from a live cloud account.
abstract interface class CloudLyrics {
  Future<LyricsText?> fetch(
    String sourceUid,
    String locator, {
    String? revision,
    required CancelToken cancel,
  });
}

/// Inert default used when cloud services are not wired.
final class NoCloudLyrics implements CloudLyrics {
  const NoCloudLyrics();

  @override
  Future<LyricsText?> fetch(
    String sourceUid,
    String locator, {
    String? revision,
    required CancelToken cancel,
  }) async => null;
}
