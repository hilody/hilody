import '../../../l10n/gen/app_localizations.dart';
import '../domain/lyrics_display_prefs.dart';

/// The name of where the phone's Now Playing puts the lyrics.
String lyricsPlaceName(AppLocalizations l10n, LyricsNowPlayingPlace place) =>
    switch (place) {
      LyricsNowPlayingPlace.card => l10n.lyricsPlaceCard,
      LyricsNowPlayingPlace.cover => l10n.lyricsPlaceCover,
      LyricsNowPlayingPlace.under => l10n.lyricsPlaceUnder,
      LyricsNowPlayingPlace.title => l10n.lyricsPlaceTitle,
    };
