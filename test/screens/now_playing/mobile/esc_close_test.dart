import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/lyrics_screen.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/lyrics_screen_route.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shell/support/player_panel_harness.dart';
import '../../../support/async_settle.dart';

void main() {
  testWidgets('Esc closes Now Playing on the mobile shell (a narrow desktop '
      'window has a keyboard)', (tester) async {
    await pumpPlayerPanel(
      tester,
      shellBody: const Text('home'),
      size: const Size(500, 800),
    );
    await openNowPlaying(tester);
    expect(find.byType(MobileNowPlaying), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await settlePanel(tester);
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(find.text('home'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Esc closes Now Playing while a control inside it has focus', (
    tester,
  ) async {
    await pumpPlayerPanel(
      tester,
      shellBody: const Text('home'),
      size: const Size(500, 800),
    );
    await openNowPlaying(tester);
    // Tab walks onto a control of the page's own Scaffold.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final focus = FocusManager.instance.primaryFocus;
    expect(focus, isNotNull);
    expect(
      focus!.context?.findAncestorWidgetOfExactType<MobileNowPlaying>(),
      isNotNull,
      reason: 'focus is inside Now Playing',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await settlePanel(tester);
    expect(find.byType(MobileNowPlaying), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Esc closes the lyrics screen over mobile Now Playing and leaves '
      'Now Playing open', (tester) async {
    await pumpPlayerPanel(
      tester,
      shellBody: const Text('home'),
      size: const Size(500, 800),
    );
    await openNowPlaying(tester);
    expect(find.byType(MobileNowPlaying), findsOneWidget);

    showLyricsScreen(tester.element(find.byType(MobileNowPlaying)));
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await settleIo(tester);
    expect(find.byType(LyricsScreen), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await settleIo(tester);
    expect(find.byType(LyricsScreen), findsNothing);
    expect(find.byType(MobileNowPlaying), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });
}
