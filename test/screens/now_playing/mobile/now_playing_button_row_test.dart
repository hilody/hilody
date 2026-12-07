import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/state/sleep_timer_provider.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/now_playing_button_row.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/support/ui_host.dart';
import '../../../playback/ui/sleep_timer/sleep_timer_modal_host.dart';

/// The row as the page lays it out: 24 dp from each screen edge.
Future<UiHost> _open(
  WidgetTester tester, {
  VoidCallback? onQueue,
  double width = 412,
  double textScale = 1,
}) => pumpWithPlayer(
  tester,
  Align(
    alignment: Alignment.topCenter,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: NowPlayingButtonRow(onQueue: onQueue),
    ),
  ),
  overrides: [
    sleepTimerProvider.overrideWith(FakeSleepTimer.new),
    ...sleepEstimates(),
  ],
  size: Size(width, 915),
  textScale: textScale,
);

FakeSleepTimer _timer(UiHost host) =>
    host.container.read(sleepTimerProvider.notifier) as FakeSleepTimer;

Finder get _tiles => find.byType(KActionTile);

void main() {
  testWidgets('Queue, Ask AI, Sleep timer, Sound: in this order, equal, 52 '
      'high, 8 apart', (tester) async {
    final handle = tester.ensureSemantics();
    await _open(tester, onQueue: () {});
    expect(_tiles, findsNWidgets(4));
    final rects = [for (var i = 0; i < 4; i++) tester.getRect(_tiles.at(i))];
    for (final r in rects) {
      expect(r.height, 52);
      expect(r.width, closeTo(rects.first.width, 0.01));
    }
    for (var i = 1; i < 4; i++) {
      expect(rects[i].left - rects[i - 1].right, 8);
    }
    expect(
      [for (var i = 0; i < 4; i++) tester.getSemantics(_tiles.at(i)).label],
      ['Queue', 'Ask AI · Coming soon', 'Sleep timer', 'Sound · Coming soon'],
    );
    handle.dispose();
  });

  testWidgets('the whole queue tile is the button, corners and edges '
      'included', (tester) async {
    var queue = 0;
    await _open(tester, onQueue: () => queue++);
    final t = tester.getRect(_tiles.first);
    for (final p in [
      t.topLeft + const Offset(2, 2),
      t.topRight + const Offset(-2, 2),
      t.bottomLeft + const Offset(2, -2),
      t.bottomRight + const Offset(-2, -2),
      t.centerLeft + const Offset(2, 0),
      t.topCenter + const Offset(0, 2),
    ]) {
      await tester.tapAt(p);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(KMotion.press);
    }
    expect(queue, 6);
  });

  testWidgets('Ask AI and Sound are one disabled button node each, covering '
      'the tile', (tester) async {
    final handle = tester.ensureSemantics();
    await _open(tester, onQueue: () {});
    for (final (i, label) in [
      (1, 'Ask AI · Coming soon'),
      (3, 'Sound · Coming soon'),
    ]) {
      final node = tester.getSemantics(_tiles.at(i));
      expect(node, isSemantics(label: label, isButton: true, isEnabled: false));
      expect(node.rect.size, tester.getSize(_tiles.at(i)));
    }
    handle.dispose();
  });

  testWidgets('Sound has its tooltip and never fires', (tester) async {
    await _open(tester, onQueue: () {});
    expect(tester.widget<KActionTile>(_tiles.at(3)).onPressed, isNull);
    expect(
      tester.widget<KActionTile>(_tiles.at(3)).tooltip,
      'Sound · Coming soon',
    );
  });

  final timers = <(String, SleepTimerState)>[
    ('minutes', runningMinutes()),
    (
      '1 h 30',
      runningMinutes(remaining: const Duration(hours: 1, minutes: 29)),
    ),
    ('720 minutes', runningMinutes(remaining: const Duration(hours: 12))),
    ('held', runningMinutes(held: true)),
    ('tracks', runningTracks()),
    ('end of album', runningEndOf(SleepTimerMode.endOfAlbum)),
    ('end of queue', runningEndOf(SleepTimerMode.endOfQueue)),
  ];

  for (final (width, scale) in [
    (412.0, 1.0),
    (412.0, 1.3),
    (412.0, 2.0),
    (360.0, 1.0),
    (360.0, 1.3),
    (360.0, 2.0),
  ]) {
    testWidgets('sleep tile at $width dp, ${scale * 100} % text: no overflow, '
        'nothing moves between states', (tester) async {
      final host = await _open(tester, width: width, textScale: scale);
      final off = tester.getRect(_tiles.at(2));
      final others = [
        for (final i in [0, 1, 3]) tester.getRect(_tiles.at(i)),
      ];
      for (final (name, state) in timers) {
        _timer(host).set(state);
        await tester.pump();
        expect(tester.takeException(), isNull, reason: name);
        expect(tester.getRect(_tiles.at(2)), off, reason: name);
        expect(
          [
            for (final i in [0, 1, 3]) tester.getRect(_tiles.at(i)),
          ],
          others,
          reason: name,
        );
      }
      _timer(host).set(const SleepTimerState.off());
      await tester.pump();
      expect(tester.getRect(_tiles.at(2)), off);
    });
  }

  testWidgets('the sleep label shows on a roomy tile and goes at 200 % text', (
    tester,
  ) async {
    final host = await _open(tester, width: 700);
    _timer(host).set(runningMinutes());
    await tester.pump();
    final label = find.descendant(
      of: _tiles.at(2),
      matching: find.text('23:41'),
    );
    expect(label, findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    final big = await _open(tester, width: 700, textScale: 2);
    _timer(big).set(runningMinutes());
    await tester.pump();
    expect(
      find.descendant(of: _tiles.at(2), matching: find.text('23:41')),
      findsNothing,
    );
    // The ring is still there and the state is in the name.
    expect(find.byType(KProgressRingIcon), findsOneWidget);
  });

  testWidgets('a tap on the sleep tile opens the timer; focus returns to it '
      'after Tắt', (tester) async {
    final host = await _open(tester);
    _timer(host).set(runningMinutes());
    await tester.pump();
    await tester.tap(_tiles.at(2));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Turn off timer'));
    expect(_timer(host).state.active, isFalse);
    expect(tester.takeException(), isNull);
    expect(
      tester.widget<KActionTile>(_tiles.at(2)).focusNode!.hasPrimaryFocus,
      isTrue,
    );
  });
}
