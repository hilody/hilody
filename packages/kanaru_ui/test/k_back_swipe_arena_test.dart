import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/back_swipe_app.dart';

final _both = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});

const _rowKey = ValueKey('row');
const _tapKey = ValueKey('tap');

/// A list with a swipeable row (actions on both sides) and a tappable row.
Widget _listPage(List<String> log) => ListView(
  key: pageKey,
  children: [
    KSwipeActions.capped(
      start: KSwipeAction(
        icon: KIcons.heart,
        label: 'start',
        onTrigger: () => log.add('start'),
      ),
      end: KSwipeAction(
        icon: KIcons.heart,
        label: 'end',
        onTrigger: () => log.add('end'),
      ),
      child: const SizedBox(
        key: _rowKey,
        height: 60,
        child: Center(child: Text('row')),
      ),
    ),
    GestureDetector(
      key: _tapKey,
      behavior: HitTestBehavior.opaque,
      onTap: () => log.add('tap'),
      onLongPress: () => log.add('long'),
      child: const SizedBox(height: 60, child: Center(child: Text('tap'))),
    ),
    for (var i = 0; i < 30; i++) SizedBox(height: 60, child: Text('item $i')),
  ],
);

double _rowX(WidgetTester tester, BackSwipeApp app) =>
    tester.getTopLeft(find.byKey(_rowKey)).dx -
    tester.getTopLeft(find.byKey(pageKey)).dx;

void main() {
  for (final slop in [18.0, 8.0]) {
    group('arena with touch slop $slop', () {
      testWidgets('inside the zone right is Back, outside it is the row', (
        tester,
      ) async {
        final app = BackSwipeApp(touchSlop: slop, page: _listPage([]));
        await app.open(tester);
        final inside = await Finger.down(tester, 24, y: 30);
        // Moves of 12 px: past a slop of 8 on the first, not yet past 18.
        await inside.move(120, steps: 10, ms: 16);
        expect(app.edge(tester), greaterThan(60));
        expect(_rowX(tester, app), 0);
        await inside.cancel();
        await tester.pumpAndSettle();

        final outside = await Finger.down(tester, 100, y: 30);
        await outside.move(60, steps: 6, ms: 16);
        expect(app.edge(tester), 0);
        expect(_rowX(tester, app), greaterThan(0));
        await outside.up();
        await tester.pumpAndSettle();
      }, variant: _both);

      testWidgets('inside the zone left is the row, not Back', (tester) async {
        final app = BackSwipeApp(touchSlop: slop, page: _listPage([]));
        await app.open(tester);
        final f = await Finger.down(tester, 44, y: 30);
        await f.move(-40, steps: 4, ms: 16);
        expect(app.edge(tester), 0);
        expect(_rowX(tester, app), lessThan(0));
        await f.up();
        await tester.pumpAndSettle();
      }, variant: _both);
    });
  }

  group('what still reaches the page from the zone', () {
    testWidgets('tap, long press and vertical scroll', (tester) async {
      final log = <String>[];
      final app = BackSwipeApp(page: _listPage(log));
      await app.open(tester);
      final y = tester.getCenter(find.byKey(_tapKey)).dy;
      await tester.tapAt(Offset(24, y));
      await tester.longPressAt(Offset(24, y));
      expect(log, ['tap', 'long']);
      final first = tester.getTopLeft(find.text('item 5')).dy;
      await tester.dragFrom(const Offset(24, 500), const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('item 5')).dy, lessThan(first - 100));
      expect(app.edge(tester), 0);
      expect(find.byKey(pageKey), findsOneWidget);
    }, variant: _both);

    testWidgets('a steep fast first move over a row gives the same result', (
      tester,
    ) async {
      final app = BackSwipeApp(page: _listPage([]));
      await app.open(tester);

      Future<(double, double)> steep(double x) async {
        final f = await Finger.down(tester, x, y: 30);
        var clock = 0;
        // One fast, steep first event, then horizontal moves.
        for (final step in const [
          Offset(25, 30),
          Offset(20, 0),
          Offset(20, 0),
        ]) {
          clock += 16;
          await f.gesture.moveBy(
            step,
            timeStamp: Duration(milliseconds: clock),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        final result = (app.edge(tester), _rowX(tester, app));
        await f.cancel();
        await tester.pumpAndSettle();
        return result;
      }

      final inside = await steep(24);
      final outside = await steep(100);
      expect(inside.$1, outside.$1);
      expect(inside.$2, closeTo(outside.$2, 1));
    }, variant: _both);

    testWidgets('a page that blocks Back leaves its rows to the finger', (
      tester,
    ) async {
      final app = BackSwipeApp(
        page: PopScope(canPop: false, child: _listPage([])),
      );
      await app.open(tester);
      final f = await Finger.down(tester, 24, y: 30);
      await f.move(60, steps: 6, ms: 16);
      expect(app.edge(tester), 0);
      expect(_rowX(tester, app), greaterThan(0));
      await f.up();
      await tester.pumpAndSettle();
    }, variant: _both);

    testWidgets('a horizontal shelf: right is Back, left is the shelf', (
      tester,
    ) async {
      final shelf = ScrollController(initialScrollOffset: 100);
      addTearDown(shelf.dispose);
      final app = BackSwipeApp(
        page: ListView(
          key: pageKey,
          controller: shelf,
          scrollDirection: Axis.horizontal,
          children: [
            for (var i = 0; i < 20; i++)
              SizedBox(width: 100, child: Text('$i')),
          ],
        ),
      );
      await app.open(tester);
      final right = await Finger.down(tester, 24, y: 30);
      await right.move(120, steps: 6, ms: 16);
      expect(app.edge(tester), greaterThan(60));
      expect(shelf.offset, 100);
      await right.cancel();
      await tester.pumpAndSettle();

      final left = await Finger.down(tester, 44, y: 30);
      await left.move(-40, steps: 4, ms: 16);
      expect(app.edge(tester), 0);
      expect(shelf.offset, greaterThan(100));
      await left.up();
      await tester.pumpAndSettle();
    }, variant: _both);
  });
}
