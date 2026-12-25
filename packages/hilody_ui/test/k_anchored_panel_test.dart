import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final key = GlobalKey();

  Widget app({
    KAnchorAlign align = KAnchorAlign.start,
    bool stayBelow = false,
    double panelHeight = 100,
    Alignment alignment = Alignment.topCenter,
  }) => MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Align(
          alignment: alignment,
          child: TextButton(
            key: key,
            onPressed: () => showKAnchoredPanel<void>(
              context,
              anchor: kAnchorRectOf(key)!,
              align: align,
              stayBelow: stayBelow,
              builder: (_) => SizedBox(
                key: const ValueKey('panel'),
                width: 200,
                height: panelHeight,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );

  testWidgets('opens under the anchor, right edges aligned for end', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(align: KAnchorAlign.end));
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
    final anchor = tester.getRect(find.byKey(key));
    final panel = tester.getRect(find.byKey(const ValueKey('panel')));
    expect(panel.right, closeTo(anchor.right, 0.5));
    expect(panel.top, greaterThan(anchor.bottom));
  });

  testWidgets('Esc closes it', (tester) async {
    await tester.pumpWidget(app());
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('panel')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('panel')), findsNothing);
  });

  testWidgets('kAnchorRectOf is null for a key that is not on screen', (
    tester,
  ) async {
    expect(kAnchorRectOf(GlobalKey()), isNull);
    expect(kAnchorRectOf(null), isNull);
  });

  group('system bars', () {
    Future<Rect> open(
      WidgetTester tester, {
      required Alignment alignment,
      double panelHeight = 100,
    }) async {
      tester.view.physicalSize = const Size(800, 390);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 30, right: 48);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(alignment: alignment, panelHeight: panelHeight),
      );
      await tester.tap(find.byKey(key));
      await tester.pumpAndSettle();
      return tester.getRect(find.byKey(const ValueKey('panel')));
    }

    testWidgets('the panel stays left of a side navigation bar', (
      tester,
    ) async {
      final panel = await open(tester, alignment: Alignment.topRight);
      expect(panel.right, lessThanOrEqualTo(800 - 48));
    });

    testWidgets('the panel stays under the status bar', (tester) async {
      final panel = await open(
        tester,
        alignment: const Alignment(0, 0.5),
        panelHeight: 232,
      );
      expect(panel.top, greaterThanOrEqualTo(30));
    });
  });

  group('a panel taller than the room under its anchor', () {
    Future<void> open(WidgetTester tester, {required bool stayBelow}) async {
      tester.view.physicalSize = const Size(800, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(stayBelow: stayBelow, panelHeight: 700));
      await tester.tap(find.byKey(key));
      await tester.pumpAndSettle();
    }

    testWidgets('moves up over the anchor by default', (tester) async {
      await open(tester, stayBelow: false);
      final anchor = tester.getRect(find.byKey(key));
      final panel = tester.getRect(find.byKey(const ValueKey('panel')));
      expect(panel.top, lessThan(anchor.bottom));
    });

    testWidgets('stays under the anchor and gets only the room below', (
      tester,
    ) async {
      await open(tester, stayBelow: true);
      final anchor = tester.getRect(find.byKey(key));
      final panel = tester.getRect(find.byKey(const ValueKey('panel')));
      expect(panel.top, closeTo(anchor.bottom + KSpace.x1, 0.5));
      expect(panel.bottom, lessThanOrEqualTo(400 - KSpace.x4 + 0.5));
    });
  });
}
