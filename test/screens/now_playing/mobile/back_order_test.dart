import 'package:kanaru/src/screens/now_playing/ui/mobile/queue_stage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/ui/mini_player.dart';
import 'package:kanaru/src/playback/ui/transport_buttons.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/lyrics_screen.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:kanaru_ui/kanaru_ui.dart' show SelectionRow;
import 'package:material_ui/material_ui.dart';

import '../../../shell/support/player_panel_harness.dart';
import '../support/lyrics_block.dart';
import '../support/song_with_lyrics.dart';
import '../../../support/icon_button_finders.dart';

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pump();
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('Back: sheet, then Now Playing, then the screen under them', (
    tester,
  ) async {
    await pumpPlayerPanel(
      tester,
      shellBody: const Text('home'),
      size: const Size(390, 844),
    );
    await openNowPlaying(tester);
    await tester.ensureVisible(byQueueTile());
    await tester.pump();
    await tester.tap(byQueueTile());
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(QueueStage), findsOneWidget);

    await _back(tester);
    expect(find.byType(QueueStage), findsNothing);
    expect(find.byType(MobileNowPlaying), findsOneWidget);

    await _back(tester);
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(find.text('home'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Back: lyrics screen, then Now Playing, then the screen under', (
    tester,
  ) async {
    await pumpPlayerPanel(
      tester,
      shellBody: const Text('home'),
      overrides: songWithLyrics(),
      size: const Size(390, 844),
    );
    await openNowPlaying(tester);
    await tapLyrics(tester);
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(LyricsScreen), findsOneWidget);

    await _back(tester);
    expect(find.byType(LyricsScreen), findsNothing);
    expect(find.byType(MobileNowPlaying), findsOneWidget);

    await _back(tester);
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(find.text('home'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  Future<void> holdRepeat(WidgetTester tester) async {
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(RepeatButton)),
    );
    await tester.pump(const Duration(milliseconds: 700));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(SelectionRow), findsNWidgets(5));
  }

  testWidgets('Back with the repeat menu open on Now Playing: menu first, '
      'then the page', (tester) async {
    await pumpPlayerPanel(
      tester,
      shellBody: const Text('home'),
      size: const Size(390, 844),
    );
    await openNowPlaying(tester);
    await holdRepeat(tester);

    await _back(tester);
    expect(find.byType(SelectionRow), findsNothing);
    expect(find.byType(MobileNowPlaying), findsOneWidget);

    await _back(tester);
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(find.text('home'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Back with the repeat menu open on the lyrics screen: menu '
      'first, then the screen', (tester) async {
    await pumpPlayerPanel(
      tester,
      shellBody: const Text('home'),
      overrides: songWithLyrics(),
      size: const Size(390, 844),
    );
    await openNowPlaying(tester);
    await tapLyrics(tester);
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(LyricsScreen), findsOneWidget);
    await holdRepeat(tester);

    await _back(tester);
    expect(find.byType(SelectionRow), findsNothing);
    expect(find.byType(LyricsScreen), findsOneWidget);

    await _back(tester);
    expect(find.byType(LyricsScreen), findsNothing);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
    'from a held mini player Back visits Now Playing before the shell',
    (tester) async {
      await pumpPlayerPanel(tester, shellBody: const Text('home'));
      await tester.longPress(find.byType(MiniPlayer));
      await settlePanel(tester);
      expect(find.byType(QueueStage), findsOneWidget);
      expect(find.byType(MobileNowPlaying), findsNothing);
      await _back(tester);
      expect(find.byType(QueueStage), findsNothing);
      expect(find.byType(MobileNowPlaying), findsOneWidget);
      await _back(tester);
      expect(find.text('home'), findsOneWidget);
    },
  );
}
