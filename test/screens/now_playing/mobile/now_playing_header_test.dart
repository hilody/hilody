import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/src/playback/state/sleep_timer_provider.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/now_playing_header.dart';
import 'package:kanaru/src/screens/now_playing/ui/now_playing_page.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/support/ui_host.dart';
import '../../../playback/ui/sleep_timer/sleep_timer_modal_host.dart';
import '../../../support/async_settle.dart';
import '../../../support/icon_button_finders.dart';

final _routes = <RouteBase>[
  GoRoute(
    path: '/now-playing',
    builder: (context, state) => const NowPlayingPage(),
  ),
];

Future<UiHost> _open(WidgetTester tester, {double textScale = 1}) async {
  final host = await pumpWithPlayer(
    tester,
    const Center(child: Text('home page')),
    overrides: [
      sleepTimerProvider.overrideWith(FakeSleepTimer.new),
      ...sleepEstimates(),
    ],
    routes: _routes,
    size: const Size(390, 844),
    textScale: textScale,
  );
  host.router!.push('/now-playing');
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await settleIo(tester);
  return host;
}

FakeSleepTimer _timer(UiHost host) =>
    host.container.read(sleepTimerProvider.notifier) as FakeSleepTimer;

Finder get _headerDot => find.descendant(
  of: find.byType(NowPlayingHeader),
  matching: find.byType(KDotIcon),
);

void main() {
  testWidgets('no timer icon in the header: a running timer moves nothing', (
    tester,
  ) async {
    final host = await _open(tester);
    final handle = tester.ensureSemantics();
    final title = find.text('1/6');
    final before = tester.getRect(title);
    final semanticsBefore = tester.getSemantics(title).rect;
    for (final state in [
      runningMinutes(),
      runningTracks(),
      const SleepTimerState.off(),
    ]) {
      _timer(host).set(state);
      await tester.pump();
      expect(_headerDot, findsNothing);
      expect(tester.getRect(title), before);
      expect(tester.getSemantics(title).rect, semanticsBefore);
    }
    handle.dispose();
  });

  testWidgets('the title is centred on the screen and the icons start 24 '
      'from its edges', (tester) async {
    await _open(tester);
    expect(tester.getCenter(find.text('1/6')).dx, closeTo(195, 0.5));
    final header = tester.getRect(find.byType(NowPlayingHeader));
    final close = tester.getRect(byIconButton('Minimise'));
    final more = tester.getRect(byIconButton('More'));
    expect(close.left, header.left + 16);
    expect(close.width, 40);
    expect(more.right, header.right - 16);
    expect(more.width, 40);
    final closeIcon = tester.getRect(find.byIcon(KIcons.collapse));
    final moreIcon = tester.getRect(find.byIcon(KIcons.moreVert));
    expect(closeIcon.left, closeTo(header.left + 24, 0.01));
    expect(moreIcon.right, closeTo(header.right - 24, 0.01));
    // The title area (the drag handle) takes everything between them.
    final handle = tester.getRect(
      find
          .descendant(
            of: find.byType(NowPlayingHeader),
            matching: find.byType(GestureDetector),
          )
          .first,
    );
    expect(handle.left, close.right);
    expect(handle.right, more.left);
  });

  testWidgets('a pull that starts at 25 % width, with no album, closes', (
    tester,
  ) async {
    final host = await _open(tester);
    final top = tester.getTopLeft(find.byType(NowPlayingHeader));
    final start = Offset(390 * 0.25, top.dy + nowPlayingHeaderHeight / 2);
    await tester.dragFrom(start, const Offset(0, 130));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(MobileNowPlaying), findsNothing);
    expect(
      host.router!.routerDelegate.currentConfiguration.last.matchedLocation,
      '/',
    );
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('at 200 % text the header grows and nothing overflows', (
    tester,
  ) async {
    final host = await _open(tester, textScale: 2);
    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byType(NowPlayingHeader)).height,
      nowPlayingHeaderTallHeight,
    );
    _timer(host).set(runningMinutes());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
