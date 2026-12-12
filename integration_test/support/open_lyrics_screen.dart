import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/domain/lyrics_status.dart';
import 'package:kanaru/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:kanaru/src/lyrics/ui/lyrics_card.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/lyrics_screen.dart';

import 'harness.dart';

/// Opens the lyrics screen from the mobile Now Playing page, by a tap on its
/// lyrics card. The playing song must have lyrics ("IT Sylt Tag", "IT Uslt
/// Tag", ...): without them the tap searches, or opens something else. A test
/// of another state opens the screen first and changes the song then.
Future<void> openLyricsScreen(WidgetTester tester, RunningApp app) async {
  await app.pumpUntil(
    () => app.container.read(playingLyricsProvider).lyrics is LyricsShown,
    what: 'the lyrics of the playing song, to open the lyrics screen from',
  );
  final card = find.byType(LyricsCard).first;
  await tester.ensureVisible(card);
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(card);
  await app.pumpUntil(
    () => find.byType(LyricsScreen).evaluate().isNotEmpty,
    what: 'the lyrics screen',
  );
}
