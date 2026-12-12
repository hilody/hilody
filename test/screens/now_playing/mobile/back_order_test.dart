import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/src/playback/ui/flight_source.dart';
import 'package:kanaru/src/playback/ui/transport_buttons.dart';
import 'package:kanaru/src/lyrics/ui/lyrics_card.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/lyrics_screen.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/queue_sheet.dart';
import 'package:kanaru/src/screens/now_playing/ui/now_playing_page.dart';
import 'package:kanaru_ui/kanaru_ui.dart' show SelectionRow;
import 'package:material_ui/material_ui.dart';

import '../../../playback/support/ui_host.dart';
import '../../../support/async_settle.dart';
import '../support/song_with_lyrics.dart';
import '../../../support/icon_button_finders.dart';

final _routes = <RouteBase>[
  GoRoute(
    path: '/now-playing',
    builder: (context, state) => const NowPlayingPage(),
  ),
];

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
    final host = await pumpWithPlayer(
      tester,
      const Text('home'),
      routes: _routes,
      size: const Size(390, 844),
    );
    host.router!.push('/now-playing');
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await settleIo(tester);
    await tester.tap(byQueueTile());
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(QueueSheetPage), findsOneWidget);

    await _back(tester);
    expect(find.byType(QueueSheetPage), findsNothing);
    expect(find.byType(MobileNowPlaying), findsOneWidget);

    await _back(tester);
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(find.text('home'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Back: lyrics screen, then Now Playing, then the screen under', (
    tester,
  ) async {
    final host = await pumpWithPlayer(
      tester,
      const Text('home'),
      overrides: songWithLyrics(),
      routes: _routes,
      size: const Size(390, 844),
    );
    host.router!.push('/now-playing');
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await settleIo(tester);
    await tester.scrollUntilVisible(
      find.byType(LyricsCard),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byType(LyricsCard));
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
    final host = await pumpWithPlayer(
      tester,
      const Text('home'),
      routes: _routes,
      size: const Size(390, 844),
    );
    host.router!.push('/now-playing');
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await settleIo(tester);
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
    final host = await pumpWithPlayer(
      tester,
      const Text('home'),
      overrides: songWithLyrics(),
      routes: _routes,
      size: const Size(390, 844),
    );
    host.router!.push('/now-playing');
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await settleIo(tester);
    await tester.scrollUntilVisible(
      find.byType(LyricsCard),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byType(LyricsCard));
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

  testWidgets('from the mini player Back returns to the screen at once', (
    tester,
  ) async {
    final source = FlightSource();
    addTearDown(source.dispose);
    final host = await pumpWithPlayer(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showQueueSheet(context, from: source),
          child: const Text('open'),
        ),
      ),
      routes: _routes,
      size: const Size(390, 844),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(QueueSheetPage), findsOneWidget);
    expect(find.byType(MobileNowPlaying), findsNothing);
    await _back(tester);
    expect(find.byType(QueueSheetPage), findsNothing);
    expect(find.text('open'), findsOneWidget);
    expect(host, isNotNull);
    await tester.pump(const Duration(seconds: 1));
  });
}
