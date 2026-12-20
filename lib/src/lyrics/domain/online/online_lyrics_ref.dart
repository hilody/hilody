import '../reading/lyrics_reading.dart';

/// How an online copy came to be shown.
enum OnlineHow {
  /// The user kept it ("Bản đã giữ"): it survives the cache.
  kept,

  /// Found by the automatic lookup and held in the cache only.
  auto,
}

/// Where online lyrics came from.
class OnlineLyricsRef {
  const OnlineLyricsRef({
    required this.providerId,
    required this.providerName,
    required this.remoteId,
    required this.how,
    this.remoteDurationMs,
    this.fromPlaying = false,
    this.reading,
  });

  /// Install id of the plugin.
  final String providerId;

  /// The plugin's name; for a kept copy the name it had when it was kept.
  final String providerName;
  final String remoteId;

  /// Duration the result declared; null when it declared none.
  final int? remoteDurationMs;
  final OnlineHow how;

  /// The lyrics come from the track's own source (its streaming plugin), not
  /// from a lyrics plugin.
  final bool fromPlaying;

  /// Optional plugin-supplied transliteration bundled with these online lyrics.
  final LyricsReading? reading;

  @override
  bool operator ==(Object other) =>
      other is OnlineLyricsRef &&
      other.providerId == providerId &&
      other.providerName == providerName &&
      other.remoteId == remoteId &&
      other.remoteDurationMs == remoteDurationMs &&
      other.how == how &&
      other.fromPlaying == fromPlaying &&
      other.reading == reading;

  @override
  int get hashCode => Object.hash(
    providerId,
    providerName,
    remoteId,
    remoteDurationMs,
    how,
    fromPlaying,
    reading,
  );

  @override
  String toString() => 'OnlineLyricsRef($providerId, $remoteId, ${how.name})';
}
