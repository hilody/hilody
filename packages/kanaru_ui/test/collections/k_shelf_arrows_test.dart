import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/finders.dart';
import '../support/host.dart';

const _desktop = Size(1300, 800);

Widget _shelf({int count = 12, bool labels = true, Key? key}) => Align(
  alignment: Alignment.topCenter,
  child: KShelf(
    key: key,
    title: 'Albums',
    itemCount: count,
    itemWidth: 140,
    height: 100,
    scrollBackLabel: labels ? 'Scroll back' : null,
    scrollForwardLabel: labels ? 'Scroll forward' : null,
    itemBuilder: (context, i) => Center(child: Text('item $i')),
  ),
);

double _offset(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels;

void main() {
  testWidgets('arrows show on desktop with more than four items', (
    tester,
  ) async {
    useWindow(tester, _desktop);
    await tester.pumpWidget(host(_shelf()));
    expect(byIconButton('Scroll back'), findsOneWidget);
    expect(byIconButton('Scroll forward'), findsOneWidget);
  });

  testWidgets('no arrows on mobile, with four items or without labels', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_shelf()));
    expect(byIconButton('Scroll forward'), findsNothing);
    useWindow(tester, _desktop);
    await tester.pumpWidget(host(_shelf(count: 4)));
    expect(byIconButton('Scroll forward'), findsNothing);
    await tester.pumpWidget(host(_shelf(labels: false)));
    expect(byIconButton('Scroll forward'), findsNothing);
  });

  testWidgets('both arrows are enabled at the ends; a press there is a no-op', (
    tester,
  ) async {
    useWindow(tester, _desktop);
    await tester.pumpWidget(host(_shelf()));
    await tester.tap(byIconButton('Scroll back'));
    await tester.pumpAndSettle();
    expect(_offset(tester), 0);
    await tester.tap(byIconButton('Scroll forward'));
    await tester.pumpAndSettle();
    expect(_offset(tester), greaterThan(0));
    for (var i = 0; i < 20; i++) {
      await tester.tap(byIconButton('Scroll forward'));
      await tester.pumpAndSettle();
    }
    final end = _offset(tester);
    await tester.tap(byIconButton('Scroll forward'));
    await tester.pumpAndSettle();
    expect(_offset(tester), end);
  });

  testWidgets('scroll offset survives a rebuild', (tester) async {
    useWindow(tester, _desktop);
    await tester.pumpWidget(host(_shelf(key: const ValueKey('s'))));
    await tester.tap(byIconButton('Scroll forward'));
    await tester.pumpAndSettle();
    final moved = _offset(tester);
    await tester.pumpWidget(host(_shelf(key: const ValueKey('s'), count: 13)));
    expect(_offset(tester), moved);
  });

  testWidgets('reduced motion jumps by 70 % of the row', (tester) async {
    useWindow(tester, _desktop);
    await tester.pumpWidget(host(_shelf(count: 30), reduceMotion: true));
    final width = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position
        .viewportDimension;
    await tester.tap(byIconButton('Scroll forward'));
    await tester.pump();
    expect(_offset(tester), closeTo(width * 0.7, 0.5));
  });
}
