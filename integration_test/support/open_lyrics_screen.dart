import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/lyrics/ui/lyrics_card.dart';
import 'package:hilody/src/lyrics/ui/now_playing_lyric_line.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/lyrics_screen.dart';

import 'harness.dart';

/// Opens the lyrics screen from the mobile Now Playing page, by a tap on its
/// lyric line, or on the lyrics card in a low window. The playing song must have lyrics ("IT Sylt Tag", "IT Uslt
/// Tag", ...): without them the tap searches, or opens something else. A test
/// of another state opens the screen first and changes the song then.
Future<void> openLyricsScreen(WidgetTester tester, RunningApp app) async {
  await app.pumpUntil(
    () => app.container.read(playingLyricsProvider).lyrics is LyricsShown,
    what: 'the lyrics of the playing song, to open the lyrics screen from',
    listen: [playingLyricsProvider],
  );
  final lyrics = find
      .byWidgetPredicate((w) => w is NowPlayingLyricLine || w is LyricsCard)
      .first;
  await tester.ensureVisible(lyrics);
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(lyrics);
  await app.pumpUntil(
    () => find.byType(LyricsScreen).evaluate().isNotEmpty,
    what: 'the lyrics screen',
  );
}
