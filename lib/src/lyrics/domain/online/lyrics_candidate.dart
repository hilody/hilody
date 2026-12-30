import '../lyrics.dart';
import '../reading/lyrics_reading.dart';

/// What to look for: the tags of a song, or the free text of the manual
/// search (no title: the title field stays null and the ranking is manual).
class LyricsQuery {
  const LyricsQuery({
    this.title,
    this.artist,
    this.artists = const [],
    this.album,
    this.duration,
  });

  final String? title;

  /// The library artist tag, possibly several names (`A; B`).
  final String? artist;

  /// The track's artists as a list, when it has one (an online track's
  /// plugin list). Used for matching only, not for the cache key.
  final List<String> artists;
  final String? album;
  final Duration? duration;
}

/// The lyrics of a [LyricsCandidate]. [syncedLrc] and [plain] are null when
/// absent or blank. Optional plugin-supplied transliteration travels alongside
/// them in [romanizedText], [romanizedLanguage], and [reading].
class LyricsBody {
  const LyricsBody({
    this.syncedLrc,
    this.plain,
    this.instrumental = false,
    this.wordTimed = false,
    this.romanizedText,
    this.romanizedLanguage,
    this.reading,
  });

  final String? syncedLrc;
  final String? plain;

  /// The plugin says the song has no words.
  final bool instrumental;

  /// [syncedLrc] has word times; found when the plugin's answer is read.
  final bool wordTimed;

  /// Cleaned romanized LRC or plain text returned by the plugin, stored in
  /// `romanized_text`. Null when absent, malformed, or misaligned.
  final String? romanizedText;

  /// BCP 47 language tag for the plugin's reading (declared by the plugin or
  /// inferred from the lyrics script), stored in `romanized_language`.
  final String? romanizedLanguage;

  /// Sanitized [LyricsReading] built from the plugin's `romanized` and/or
  /// `ruby` output.
  final LyricsReading? reading;

  LyricsKind get kind =>
      LyricsKind.of(synced: syncedLrc != null, wordTimed: wordTimed);

  bool get hasLyrics => syncedLrc != null || plain != null;

  /// Something to use: words or the instrumental flag.
  bool get isUsable => hasLyrics || instrumental;
}

/// A result of a plugin's `search`, already checked by the reader.
class LyricsCandidate {
  const LyricsCandidate({
    required this.providerId,
    required this.remoteId,
    required this.title,
    required this.artist,
    this.album,
    this.duration,
    this.artworkUrl,
    this.body,
  });

  /// Install id of the plugin that returned it.
  final String providerId;

  /// Identifies the result inside its plugin.
  final String remoteId;
  final String title;
  final String artist;
  final String? album;
  final Duration? duration;

  /// Picture of the result, `https` only; only shown, never saved to the song.
  final String? artworkUrl;

  /// Null when the search answered without lyrics (a two-step source).
  final LyricsBody? body;

  bool get hasBody => body?.isUsable ?? false;

  /// What a rejected result is remembered by.
  ({String providerId, String remoteId}) get ref =>
      (providerId: providerId, remoteId: remoteId);

  LyricsCandidate withBody(LyricsBody? body) => LyricsCandidate(
    providerId: providerId,
    remoteId: remoteId,
    title: title,
    artist: artist,
    album: album,
    duration: duration,
    artworkUrl: artworkUrl,
    body: body,
  );
}
