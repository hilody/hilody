import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/lyrics_cover_side_provider.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_line.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/lyrics_screen.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_cover_sides.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_deck.dart';
import 'package:hilody_ui/hilody_ui.dart' show KBottomDeck, KPressable;

import 'harness.dart';

/// The lyrics of the mobile Now Playing page: the line under the cover or the
/// title, the two sided cover, or the lyrics page of the card in a low window.
Finder nowPlayingLyrics() => find.byWidgetPredicate(
  (w) =>
      w is NowPlayingLyricLine ||
      w is NowPlayingCoverSides ||
      (w is NowPlayingDeck && w.lyricsPage),
  description: 'the lyrics of Now Playing',
);

/// Opens the lyrics screen from the mobile Now Playing page, by a tap on its
/// lyric line or on the lyrics page of the card, or by a hold on the lyrics
/// side of the cover. The playing
/// song must have lyrics ("IT Sylt Tag", "IT Uslt
/// Tag", ...): without them the tap searches, or opens something else. A test
/// of another state opens the screen first and changes the song then.
Future<void> openLyricsScreen(WidgetTester tester, RunningApp app) async {
  await app.pumpUntil(
    () => app.container.read(playingLyricsProvider).lyrics is LyricsShown,
    what: 'the lyrics of the playing song, to open the lyrics screen from',
    listen: [playingLyricsProvider],
  );
  final lyrics = nowPlayingLyrics().first;
  await tester.ensureVisible(lyrics);
  await tester.pump(const Duration(milliseconds: 400));
  if (tester.widget(lyrics) is NowPlayingCoverSides) {
    if (!app.container.read(lyricsCoverSideProvider)) {
      await tester.tap(lyrics);
      await tester.pump(const Duration(milliseconds: 400));
    }
    await tester.longPress(lyrics);
  } else {
    await tester.tap(
      tester.widget(lyrics) is NowPlayingDeck
          ? find.descendant(
              of: find.byType(KBottomDeck),
              matching: find.byType(KPressable),
            )
          : lyrics,
    );
  }
  await app.pumpUntil(
    () => find.byType(LyricsScreen).evaluate().isNotEmpty,
    what: 'the lyrics screen',
  );
}
