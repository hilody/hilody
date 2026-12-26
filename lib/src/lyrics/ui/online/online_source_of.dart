import '../../domain/lyrics.dart';
import '../../domain/lyrics_status.dart';

/// The plugin behind what a track shows, when that is online lyrics.
class OnlineShown {
  const OnlineShown({
    required this.providerId,
    required this.providerName,
    required this.kind,
    this.instrumental = false,
    this.fromPlaying = false,
  });

  final String providerId;

  /// The name the lyrics were found or kept with.
  final String providerName;
  final LyricsKind kind;
  final bool instrumental;

  /// The lyrics are the track's own source's (its streaming plugin), not a
  /// lyrics plugin's.
  final bool fromPlaying;
}

/// The online source of [lyrics]; null for anything that is not shown online
/// lyrics (local lyrics, a lookup state, off).
OnlineShown? onlineShownOf(TrackLyrics lyrics) => switch (lyrics) {
  LyricsShown(:final lyrics) when lyrics.online != null => OnlineShown(
    providerId: lyrics.online!.providerId,
    providerName: lyrics.online!.providerName,
    kind: lyrics.kind,
    fromPlaying: lyrics.online!.fromPlaying,
  ),
  LyricsInstrumental(:final ref) => OnlineShown(
    providerId: ref.providerId,
    providerName: ref.providerName,
    kind: LyricsKind.plain,
    instrumental: true,
    fromPlaying: ref.fromPlaying,
  ),
  _ => null,
};
