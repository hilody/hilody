import 'dart:ui' show PointerDeviceKind, Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

Widget _tile(Widget tile) => Align(
  alignment: Alignment.topLeft,
  child: SizedBox(width: 200, child: tile),
);

Color _dotColor(WidgetTester tester) {
  final dot = tester
      .widgetList<DecoratedBox>(
        find.descendant(
          of: find.byType(KDotTile),
          matching: find.byType(DecoratedBox),
        ),
      )
      .map((d) => d.decoration)
      .whereType<BoxDecoration>()
      .firstWhere((d) => d.shape == BoxShape.circle);
  return dot.color!;
}

void main() {
  tearDown(
    () => FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.automatic,
  );

  testWidgets('is one button named by its label and taps', (tester) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    useWindow(tester, const Size(400, 400));
    await tester.pumpWidget(
      host(_tile(KDotTile(label: 'Hip hop', onTap: () => taps++))),
    );
    final data = tester
        .getSemantics(find.bySemanticsLabel('Hip hop'))
        .getSemanticsData();
    expect(data.flagsCollection.isButton, isTrue);
    expect(data.flagsCollection.isEnabled, Tristate.isTrue);
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    await tester.tap(find.byType(KDotTile));
    expect(taps, 1);
    handle.dispose();
  });

  testWidgets('without onTap it is disabled', (tester) async {
    final handle = tester.ensureSemantics();
    useWindow(tester, const Size(400, 400));
    await tester.pumpWidget(host(_tile(const KDotTile(label: 'Pop'))));
    final data = tester
        .getSemantics(find.bySemanticsLabel('Pop'))
        .getSemanticsData();
    expect(data.flagsCollection.isEnabled, Tristate.isFalse);
    expect(data.hasAction(SemanticsAction.tap), isFalse);
    handle.dispose();
  });

  testWidgets('the dot takes the plugin colour; none = primary', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 400));
    await tester.pumpWidget(
      host(_tile(const KDotTile(label: 'Rock', color: 0xE91E63))),
    );
    expect(_dotColor(tester), const Color(0xFFE91E63));
    await tester.pumpWidget(host(_tile(const KDotTile(label: 'Rock'))));
    final primary = Theme.of(tester.element(find.byType(KDotTile))).colorScheme;
    expect(_dotColor(tester), primary.primary);
  });

  testWidgets('a long name stays on one line with an ellipsis', (tester) async {
    useWindow(tester, const Size(400, 400));
    await tester.pumpWidget(
      host(_tile(KDotTile(label: 'Nhạc ' * 40, onTap: () {}))),
    );
    final text = tester.widget<Text>(find.byType(Text));
    expect(text.maxLines, 1);
    expect(text.overflow, TextOverflow.ellipsis);
    expect(
      tester.getSize(find.byType(KDotTile)).height,
      KDotTile.extentOf(TextScaler.noScaling),
    );
  });

  testWidgets('grows with the text scale and matches extentOf', (tester) async {
    useWindow(tester, const Size(400, 400));
    await tester.pumpWidget(
      host(_tile(KDotTile(label: 'Pop', onTap: () {})), textScale: 1.0),
    );
    expect(tester.getSize(find.byType(KDotTile)).height, KDotTile.minHeight);
    await tester.pumpWidget(
      host(_tile(KDotTile(label: 'Pop', onTap: () {})), textScale: 3.0),
    );
    final big = tester.getSize(find.byType(KDotTile)).height;
    expect(big, greaterThan(KDotTile.minHeight));
    expect(big, KDotTile.extentOf(const TextScaler.linear(3.0)));
  });

  testWidgets('hover and press layer the face, Tab shows the focus ring', (
    tester,
  ) async {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    useWindow(tester, const Size(400, 400));
    await tester.pumpWidget(host(_tile(KDotTile(label: 'Pop', onTap: () {}))));
    Color face() => tester
        .widgetList<DecoratedBox>(
          find.descendant(
            of: find.byType(KDotTile),
            matching: find.byType(DecoratedBox),
          ),
        )
        .map((d) => d.decoration)
        .whereType<ShapeDecoration>()
        .first
        .color!;
    final rest = face();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.byType(KDotTile)));
    await tester.pumpAndSettle();
    final hovered = face();
    expect(hovered, isNot(rest));
    await mouse.down(tester.getCenter(find.byType(KDotTile)));
    await tester.pump();
    final pressed = face();
    expect(pressed, isNot(hovered));
    await mouse.up();
    await mouse.removePointer();
    await tester.pumpAndSettle();

    // Keyboard: Tab reaches the tile and the 2 px ring is drawn.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(tester.widget<KFocusRing>(find.byType(KFocusRing)).visible, isTrue);
  });

  testWidgets('skeleton has no semantics and does not react to taps', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    useWindow(tester, const Size(400, 400));
    await tester.pumpWidget(host(_tile(const KDotTile.skeleton())));
    expect(find.byType(Text), findsNothing);
    expect(find.bySemanticsLabel(RegExp('.+')), findsNothing);
    expect(tester.getSize(find.byType(KDotTile)).height, KDotTile.minHeight);
    handle.dispose();
  });
}
