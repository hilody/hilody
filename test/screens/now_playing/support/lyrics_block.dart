import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_line.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_deck.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show KBottomDeck, KPressable, KStatusLine;

/// The lyrics of the mobile Now Playing page: the line under the cover, or the
/// deck with its lyrics page on a low screen. The page shows one of them.
Finder lyricsBlock() => find.byWidgetPredicate(
  (w) => w is NowPlayingLyricLine || (w is NowPlayingDeck && w.lyricsPage),
  description: 'the lyric line or the deck with the lyrics',
);

/// The deck while it has the lyrics page.
Finder lyricsDeck() => find.byWidgetPredicate(
  (w) => w is NowPlayingDeck && w.lyricsPage,
  description: 'the deck with the lyrics',
);

/// Swipes the deck from its lyrics page back to what plays next; nothing to
/// do where it has no lyrics page.
Future<void> showNextPage(WidgetTester tester) async {
  if (lyricsDeck().evaluate().isEmpty) return;
  await tester.ensureVisible(find.byType(KBottomDeck));
  await tester.pump();
  await tester.drag(find.byType(KBottomDeck), const Offset(120, 0));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// Tap the lyrics. On the line: the status sentence when present, since the
/// centre of the block can land on Hide.
Future<void> tapLyrics(WidgetTester tester) async {
  final block = lyricsBlock();
  await tester.ensureVisible(block);
  await tester.pump();
  if (tester.widget(block) is NowPlayingDeck) {
    await tester.tap(
      find.descendant(
        of: find.byType(KBottomDeck),
        matching: find.byType(KPressable),
      ),
    );
    return;
  }
  final status = find.descendant(of: block, matching: find.byType(KStatusLine));
  if (status.evaluate().isEmpty) {
    await tester.tap(block);
    return;
  }
  final sentence = find.descendant(
    of: status,
    matching: find.text(tester.widget<KStatusLine>(status).text),
  );
  await tester.tapAt(tester.getCenter(sentence));
}
