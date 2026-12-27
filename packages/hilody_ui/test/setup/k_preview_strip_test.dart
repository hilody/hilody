import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

String _name(int i) => 'Style $i';

/// The strip over [count] options, holding the choice like a page does.
class _Page extends StatefulWidget {
  const _Page({
    required this.count,
    required this.chosen,
    this.start = 0,
    this.unreadable = const {},
  });

  final int count;
  final int start;
  final Set<int> unreadable;
  final List<int> chosen;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  late int _selected = widget.start;

  void select(int i) => setState(() => _selected = i);

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: KPreviewStrip<int>(
      label: 'Styles',
      positionLabel: (t, i, n) => '$t, $i of $n',
      scrollBackLabel: 'Back',
      scrollForwardLabel: 'Forward',
      selected: _selected,
      onChanged: (i) {
        widget.chosen.add(i);
        select(i);
      },
      options: [
        for (var i = 0; i < widget.count; i++)
          KPreviewOption<int>(
            value: i,
            preview: const SizedBox.shrink(),
            title: _name(i),
            unreadable: widget.unreadable.contains(i),
          ),
      ],
    ),
  );
}

Finder _card(int i) => find.byWidgetPredicate(
  (w) => w is KSeekStyleCard && w.title == _name(i),
  description: 'the card ${_name(i)}',
);

Finder _arrow(String name) => find.byWidgetPredicate(
  (w) => w is KIconButton && w.tooltip == name,
  description: 'the arrow $name',
);

double _offset(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels;

bool _whole(WidgetTester tester, int i) {
  final card = tester.getRect(_card(i));
  final row = tester.getRect(find.byType(Scrollable));
  return card.left >= row.left && card.right <= row.right;
}

void main() {
  testWidgets('it opens at the chosen card, builds only the cards near it and '
      'keeps the order when another one is chosen', (tester) async {
    useWindow(tester, const Size(400, 800));
    final chosen = <int>[];
    await tester.pumpWidget(host(_Page(count: 40, start: 25, chosen: chosen)));
    await tester.pumpAndSettle();
    final card = tester.getCenter(_card(25));
    expect(card.dx, closeTo(200, 1));
    expect(
      find.byType(KSeekStyleCard, skipOffstage: false).evaluate().length,
      lessThan(12),
    );
    expect(_card(0), findsNothing);

    await tester.tap(_card(26));
    await tester.pumpAndSettle();
    expect(chosen, [26]);
    expect(_whole(tester, 26), isTrue);
    // Still 25 then 26: the chosen one does not move to the front.
    expect(
      tester.getCenter(_card(25)).dx,
      lessThan(tester.getCenter(_card(26)).dx),
    );
  });

  testWidgets('a choice made elsewhere is brought into view', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_Page(count: 40, chosen: [])));
    await tester.pumpAndSettle();
    expect(_offset(tester), 0);
    tester.state<_PageState>(find.byType(_Page)).select(30);
    await tester.pumpAndSettle();
    expect(_whole(tester, 30), isTrue);
  });

  testWidgets('one Tab stop on the chosen card; arrows, Home and End choose; '
      'an unreadable card only takes the focus', (tester) async {
    useWindow(tester, const Size(1280, 800));
    final chosen = <int>[];
    await tester.pumpWidget(
      host(
        Column(
          children: [
            _Page(count: 40, start: 3, chosen: chosen, unreadable: const {5}),
            TextButton(onPressed: () {}, child: const Text('after')),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    bool focused(int i) =>
        tester.widget<KSeekStyleCard>(_card(i)).focusNode!.hasPrimaryFocus;
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(focused(3), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(chosen, [4]);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(focused(5), isTrue);
    expect(chosen, [4]);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(focused(39), isTrue);
    expect(chosen.last, 39);
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    expect(focused(0), isTrue);
    expect(chosen.last, 0);
    // The next Tab leaves the row.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(
      Focus.of(tester.element(find.text('after'))).hasPrimaryFocus,
      isTrue,
    );
  });

  testWidgets('an arrow with a modifier held is left to the app', (
    tester,
  ) async {
    useWindow(tester, const Size(1280, 800));
    final chosen = <int>[];
    await tester.pumpWidget(host(_Page(count: 8, start: 3, chosen: chosen)));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    for (final held in [
      LogicalKeyboardKey.altLeft,
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.metaLeft,
    ]) {
      await tester.sendKeyDownEvent(held);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(held);
      await tester.pumpAndSettle();
    }
    expect(chosen, isEmpty);
  });

  testWidgets('a screen reader hears the group and the place of each card', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(_Page(count: 3, chosen: [])));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Styles'), findsOneWidget);
    final node = tester.getSemantics(find.bySemanticsLabel('Style 0, 1 of 3'));
    expect(node.flagsCollection.isSelected.toBoolOrNull(), isTrue);
    expect(node.flagsCollection.isInMutuallyExclusiveGroup, isTrue);
    expect(find.bySemanticsLabel('Style 2, 3 of 3'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a sideways drag from the screen edge does not scroll the row, '
      'a tap there still chooses', (tester) async {
    useWindow(tester, const Size(400, 800));
    final chosen = <int>[];
    await tester.pumpWidget(host(_Page(count: 40, chosen: chosen)));
    await tester.pumpAndSettle();
    final y = tester.getCenter(_card(0)).dy;
    await tester.dragFrom(Offset(395, y), const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(_offset(tester), 0);
    await tester.dragFrom(Offset(300, y), const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(_offset(tester), greaterThan(0));

    await tester.tapAt(Offset(10, y));
    await tester.pumpAndSettle();
    expect(chosen, hasLength(1));
  });

  testWidgets('desktop: arrow buttons only where there is more, and a mouse '
      'drag scrolls', (tester) async {
    useWindow(tester, const Size(1280, 800));
    await tester.pumpWidget(host(_Page(count: 40, chosen: [])));
    await tester.pumpAndSettle();
    expect(_arrow('Back'), findsNothing);
    await tester.tap(_arrow('Forward'));
    await tester.pumpAndSettle();
    final paged = _offset(tester);
    expect(paged, greaterThan(0));
    expect(_arrow('Back'), findsOneWidget);
    await tester.drag(
      find.byType(Scrollable),
      const Offset(-300, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(_offset(tester), greaterThan(paged));
  });

  for (final (width, scale) in [(320.0, 1.0), (320.0, 2.0), (1280.0, 2.0)]) {
    testWidgets('$width wide at ×$scale: nothing overflows', (tester) async {
      useWindow(tester, Size(width, 800));
      await tester.pumpWidget(
        host(
          _Page(count: 8, start: 2, chosen: [], unreadable: const {3}),
          textScale: scale,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // A part of one more tile always shows.
      expect(_whole(tester, 2), isTrue);
    });
  }

  testWidgets('a row always shows a part of one more tile', (tester) async {
    for (final (width, desktop, shown) in [
      (361.0, false, 2),
      (288.0, false, 1),
      (720.0, true, 3),
    ]) {
      final tile = previewStripTileWidth(width, desktop: desktop, textScale: 1);
      final whole = (width - 16) / (tile + 12);
      expect(whole.floor(), shown, reason: '$width');
      expect(whole - whole.floor(), greaterThan(0.15), reason: '$width');
    }
  });
}
