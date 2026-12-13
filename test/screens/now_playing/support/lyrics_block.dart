import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/ui/lyrics_card.dart';
import 'package:kanaru/src/lyrics/ui/now_playing_lyric_line.dart';
import 'package:kanaru_ui/kanaru_ui.dart' show KStatusLine;

/// The lyrics of the mobile Now Playing page: the line under the cover, or the
/// card under the buttons on a low screen. The page shows one of them.
Finder lyricsBlock() => find.byWidgetPredicate(
  (w) => w is NowPlayingLyricLine || w is LyricsCard,
  description: 'the lyric line or the lyrics card',
);

/// Tap the status sentence when present. The centre of the block can land
/// on Hide when it is the only button below the sentence.
Future<void> tapLyrics(WidgetTester tester) async {
  final block = lyricsBlock();
  await tester.ensureVisible(block);
  await tester.pump();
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
