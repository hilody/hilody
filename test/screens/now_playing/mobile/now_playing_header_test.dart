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
import '../../../shell/support/player_panel_harness.dart';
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
  testWidgets('the header holds no text, and a running timer moves nothing', (
    tester,
  ) async {
    final host = await _open(tester);
    final header = find.byType(NowPlayingHeader);
    expect(
      find.descendant(of: header, matching: find.byType(Text)),
      findsNothing,
    );
    final close = tester.getRect(byIconButton('Minimise'));
    final more = tester.getRect(byIconButton('More'));
    for (final state in [
      runningMinutes(),
      runningTracks(),
      const SleepTimerState.off(),
    ]) {
      _timer(host).set(state);
      await tester.pump();
      expect(_headerDot, findsNothing);
      expect(tester.getRect(byIconButton('Minimise')), close);
      expect(tester.getRect(byIconButton('More')), more);
    }
  });

  testWidgets('the icons start 24 from the edges, in onSurface, and the '
      'pull area takes everything between them', (tester) async {
    await _open(tester);
    final scheme = Theme.of(tester.element(find.byType(NowPlayingHeader)))
        .colorScheme;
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
    expect(
      tester.widget<Icon>(find.byIcon(KIcons.collapse)).color,
      scheme.onSurface,
    );
    expect(
      tester.widget<Icon>(find.byIcon(KIcons.moreVert)).color,
      scheme.onSurface,
    );
    final handle = tester.getRect(
      find
          .descendant(
            of: find.byType(NowPlayingHeader),
            matching: find.byType(RawGestureDetector),
          )
          .first,
    );
    expect(handle.left, close.right);
    expect(handle.right, more.left);
    expect(handle.height, header.height);
  });

  testWidgets('the pull area is out of the accessibility tree; the two '
      'buttons are in it', (tester) async {
    final handle = tester.ensureSemantics();
    await _open(tester);
    final header = find.byType(NowPlayingHeader);
    final pull = find.descendant(
      of: header,
      matching: find.byType(RawGestureDetector),
    );
    expect(
      find.ancestor(
        of: pull.first,
        matching: find.byWidgetPredicate(
          (w) => w is ExcludeSemantics && w.excluding,
        ),
      ),
      findsWidgets,
    );
    for (final tooltip in ['Minimise', 'More']) {
      expect(
        tester.getSemantics(byIconButton(tooltip)),
        isSemantics(label: tooltip, isButton: true, hasTapAction: true),
      );
    }
    handle.dispose();
  });

  testWidgets('a pull that starts at 25 % width closes', (tester) async {
    await pumpPlayerPanel(tester, size: const Size(390, 844));
    await openNowPlaying(tester);
    final top = tester.getTopLeft(find.byType(NowPlayingHeader));
    final start = Offset(390 * 0.25, top.dy + nowPlayingHeaderHeight / 2);
    final g = await tester.startGesture(start);
    for (var i = 1; i <= 6; i++) {
      await g.moveBy(
        Offset(0, (KPanelFeel.commitDistance + 30) / 6),
        timeStamp: Duration(milliseconds: i * 100),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up(timeStamp: const Duration(milliseconds: 650));
    await settlePanel(tester);
    expect(find.byType(MobileNowPlaying), findsNothing);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('the header is 56 high at ${scale * 100} % text, nothing '
        'overflows', (tester) async {
      final host = await _open(tester, textScale: scale);
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(NowPlayingHeader)).height, 56);
      _timer(host).set(runningMinutes());
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  }
}
