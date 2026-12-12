import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/ui/lyrics_card.dart';
import 'package:kanaru/src/lyrics/ui/now_playing_lyric_line.dart';

/// The lyrics of the mobile Now Playing page: the line under the cover, or the
/// card under the buttons on a low screen. The page shows one of them.
Finder lyricsBlock() => find.byWidgetPredicate(
  (w) => w is NowPlayingLyricLine || w is LyricsCard,
  description: 'the lyric line or the lyrics card',
);

/// Taps whichever of them is there, scrolled into view.
Future<void> tapLyrics(WidgetTester tester) async {
  await tester.ensureVisible(lyricsBlock());
  await tester.pump();
  await tester.tap(lyricsBlock());
}
