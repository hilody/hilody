import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/finders.dart';
import '../support/host.dart';

Widget _shelf({VoidCallback? onSeeAll, int count = 5}) => Align(
  alignment: Alignment.topCenter,
  child: KShelf(
    title: 'Albums',
    seeAllTooltip: 'See all',
    seeAllLabel: 'See all: Albums',
    onSeeAll: onSeeAll,
    itemCount: count,
    itemWidth: 140,
    height: 180,
    itemBuilder: (context, i) => ColoredBox(
      color: const Color(0xFF999999),
      child: Center(child: Text('item $i')),
    ),
  ),
);

void main() {
  for (final (name, brightness, scale) in hostVariants) {
    testWidgets('renders title and items ($name)', (tester) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(
          _shelf(onSeeAll: () {}),
          brightness: brightness,
          textScale: scale,
        ),
      );
      expect(find.text('Albums'), findsOneWidget);
      expect(find.text('item 0'), findsOneWidget);
      expect(byIconButton('See all'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('items have the fixed width and scroll sideways', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_shelf(count: 12)));
    expect(tester.getSize(find.text('item 0').first).width, lessThan(140));
    expect(
      tester
          .getSize(
            find
                .ancestor(
                  of: find.text('item 0'),
                  matching: find.byType(SizedBox),
                )
                .first,
          )
          .width,
      140,
    );
    expect(find.text('item 11'), findsNothing);
    await tester.drag(find.byType(ListView), const Offset(-3000, 0));
    await tester.pumpAndSettle();
    expect(find.text('item 11'), findsOneWidget);
  });

  testWidgets('the title and the button open "see all", one button', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final handle = tester.ensureSemantics();
    var opened = 0;
    await tester.pumpWidget(host(_shelf(onSeeAll: () => opened++)));
    expect(find.bySemanticsLabel('See all: Albums'), findsOneWidget);
    await tester.tap(find.text('Albums'));
    expect(opened, 1);
    await tester.tap(byIconButton('See all'));
    expect(opened, 2);
    handle.dispose();
  });

  testWidgets('without onSeeAll there is no button', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_shelf()));
    expect(find.byType(KIconButton), findsNothing);
  });

  testWidgets('desktop shelf with many items has no scroll buttons', (
    tester,
  ) async {
    useWindow(tester, const Size(1300, 800));
    await tester.pumpWidget(host(_shelf(count: 12, onSeeAll: () {})));
    expect(find.byType(KIconButton), findsOneWidget);
  });

  testWidgets('a mouse drag scrolls the row and a tap on an item still works', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    var taps = 0;
    await tester.pumpWidget(
      host(
        Align(
          alignment: Alignment.topCenter,
          child: KShelf(
            title: 'Albums',
            itemCount: 12,
            itemWidth: 140,
            height: 100,
            itemBuilder: (_, i) => GestureDetector(
              onTap: () => taps++,
              child: Center(child: Text('item $i')),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('item 0'));
    expect(taps, 1);
    await tester.dragFrom(
      tester.getCenter(find.text('item 0')),
      const Offset(-3000, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(find.text('item 11'), findsOneWidget);
  });

  testWidgets('Shift + wheel scrolls the row sideways', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_shelf(count: 12)));
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('item 0')));
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(find.text('item 0')),
        scrollDelta: const Offset(0, 200),
      ),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(0));
  });
}
