import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

void main() {
  testWidgets('the surface sits 16 dp inside the panel', (tester) async {
    await tester.pumpWidget(
      host(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            child: KMenuEdgeInset.surface(
              color: const Color(0xFFEEEEEE),
              child: const SizedBox(height: 40),
            ),
          ),
        ),
      ),
    );
    final rect = tester.getRect(find.byType(Material).last);
    expect(rect.left, KSpace.x4);
    expect(rect.width, 300 - 2 * KSpace.x4);
  });

  testWidgets('the transparent panel leaves room for the shadow', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        Align(
          alignment: Alignment.topLeft,
          child: KMenuEdgeInset.surface(
            color: const Color(0xFFEEEEEE),
            child: const SizedBox(width: 100, height: 40),
          ),
        ),
      ),
    );
    final surface = tester.getRect(find.byType(Material).last);
    final panel = tester.getRect(find.byType(Padding).last);
    expect(surface.top - panel.top, KMenuEdgeInset.shadowRoom);
    expect(panel.bottom - surface.bottom, KMenuEdgeInset.shadowRoom);
    expect(KMenuEdgeInset.alignmentOffset.dy, -KMenuEdgeInset.shadowRoom);
    expect(KMenuEdgeInset.shadowRoom, greaterThanOrEqualTo(8));
  });

  test('the panel has no surface of its own', () {
    final style = KMenuEdgeInset.style();
    expect(style.backgroundColor?.resolve({}), Colors.transparent);
    expect(style.elevation?.resolve({}), 0);
  });

  group('KEdgeInsetMenu', () {
    const menuHeight = 200.0;

    Future<Rect> openAt(
      WidgetTester tester, {
      required Size window,
      required Alignment alignment,
      required bool above,
      double menuWidth = 160,
    }) async {
      useWindow(tester, window);
      final controller = MenuController();
      await tester.pumpWidget(
        host(
          Align(
            alignment: alignment,
            child: KEdgeInsetMenu(
              controller: controller,
              color: const Color(0xFFEEEEEE),
              above: above,
              menu: SizedBox(
                key: const Key('rows'),
                width: menuWidth,
                height: menuHeight,
              ),
              builder: (context, controller, _) =>
                  const SizedBox.square(key: Key('anchor'), dimension: 48),
            ),
          ),
        ),
      );
      controller.open();
      await tester.pumpAndSettle();
      return tester.getRect(find.byKey(const Key('rows')));
    }

    Rect anchor(WidgetTester tester) =>
        tester.getRect(find.byKey(const Key('anchor')));

    testWidgets('above: the surface ends at the top of the anchor', (
      tester,
    ) async {
      final menu = await openAt(
        tester,
        window: const Size(412, 915),
        alignment: Alignment.bottomCenter,
        above: true,
      );
      expect(menu.height, menuHeight);
      expect(menu.bottom, anchor(tester).top);
    });

    testWidgets('above on a very tall window', (tester) async {
      final menu = await openAt(
        tester,
        window: const Size(412, 4000),
        alignment: Alignment.center,
        above: true,
      );
      expect(menu.bottom, anchor(tester).top);
    });

    testWidgets('above without room falls back to below', (tester) async {
      final menu = await openAt(
        tester,
        window: const Size(412, 915),
        alignment: Alignment.topCenter,
        above: true,
      );
      expect(menu.top, anchor(tester).bottom);
    });

    testWidgets(
      'above keeps 16 dp from the side edges, a menu as wide as the screen allows',
      (tester) async {
        for (final alignment in [Alignment.bottomLeft, Alignment.bottomRight]) {
          final menu = await openAt(
            tester,
            window: const Size(360, 640),
            alignment: alignment,
            above: true,
            menuWidth: 300,
          );
          expect(menu.left, greaterThanOrEqualTo(KSpace.x4));
          expect(360 - menu.right, greaterThanOrEqualTo(KSpace.x4));
        }
      },
    );

    testWidgets('not above: opens below, as a plain menu does', (tester) async {
      final menu = await openAt(
        tester,
        window: const Size(412, 915),
        alignment: Alignment.center,
        above: false,
      );
      expect(menu.top, anchor(tester).bottom);
    });

    testWidgets('the rows grow with the text scale while open: the lower edge '
        'stays at the top of the anchor', (tester) async {
      useWindow(tester, const Size(412, 915));
      final controller = MenuController();
      final height = ValueNotifier<double>(menuHeight);
      addTearDown(height.dispose);
      // One instance: only a media query change may rebuild it.
      final menu = KEdgeInsetMenu(
        controller: controller,
        color: const Color(0xFFEEEEEE),
        above: true,
        menu: ValueListenableBuilder<double>(
          valueListenable: height,
          builder: (context, h, _) =>
              SizedBox(key: const Key('rows'), width: 160, height: h),
        ),
        builder: (context, controller, _) =>
            const SizedBox.square(key: Key('anchor'), dimension: 48),
      );
      Future<void> pump(double scale) => tester.pumpWidget(
        host(
          Align(alignment: Alignment.bottomCenter, child: menu),
          textScale: scale,
        ),
      );
      await pump(1);
      controller.open();
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byKey(const Key('rows'))).bottom,
        anchor(tester).top,
      );
      height.value = 300;
      await pump(1.5);
      await tester.pumpAndSettle();
      final rows = tester.getRect(find.byKey(const Key('rows')));
      expect(rows.height, 300);
      expect(rows.bottom, anchor(tester).top);
    });

    testWidgets('under a SafeArea the status bar still counts: no room above '
        'opens below', (tester) async {
      useWindow(tester, const Size(412, 915));
      tester.view.padding = const FakeViewPadding(top: 100);
      addTearDown(tester.view.resetPadding);
      final controller = MenuController();
      await tester.pumpWidget(
        host(
          SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              // Room above for the menu in the window (anchor at 250 + 8 - 200
              // = 58), but not below the status bar (100).
              child: Padding(
                padding: const EdgeInsets.only(top: 150),
                child: KEdgeInsetMenu(
                  controller: controller,
                  color: const Color(0xFFEEEEEE),
                  above: true,
                  menu: const SizedBox(
                    key: Key('rows'),
                    width: 160,
                    height: menuHeight,
                  ),
                  builder: (context, controller, _) =>
                      const SizedBox.square(key: Key('anchor'), dimension: 48),
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.getRect(find.byKey(const Key('anchor'))).top, 250);
      controller.open();
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byKey(const Key('rows'))).top,
        anchor(tester).bottom,
      );
    });
  });
}
