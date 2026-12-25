import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/src/widgets/anchored_panel_layout.dart';
import 'package:hilody_ui/src/widgets/k_anchored_panel.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const window = Size(800, 600);
  const anchor = Rect.fromLTWH(100, 300, 40, 40);

  group('default placement', () {
    test('flips above the anchor when the panel does not fit below', () {
      final layout = AnchoredPanelLayout(anchor);
      final pos = layout.getPositionForChild(window, const Size(200, 270));
      expect(pos.dy, anchor.top - 4 - 270);
    });

    test('keeps the old child height limit', () {
      final box = AnchoredPanelLayout(
        anchor,
        system: const EdgeInsets.only(bottom: 10),
      ).getConstraintsForChild(BoxConstraints.loose(window));
      expect(box.maxHeight, 600 - 32 - 10);
    });
  });

  group('stayBelow', () {
    test('never moves above the anchor, however tall the child', () {
      final layout = AnchoredPanelLayout(anchor, stayBelow: true);
      final pos = layout.getPositionForChild(window, const Size(200, 500));
      expect(pos.dy, anchor.bottom + 4);
    });

    test('limits the child to the room under the anchor', () {
      final box = AnchoredPanelLayout(
        anchor,
        system: const EdgeInsets.only(bottom: 10),
        stayBelow: true,
      ).getConstraintsForChild(BoxConstraints.loose(window));
      // 600 - 16 (edge) - 10 (inset) - (340 + 4) (anchor bottom and gap).
      expect(box.maxHeight, 230);
    });

    test('keeps a valid, positive height when the anchor is at the bottom', () {
      const low = Rect.fromLTWH(100, 590, 40, 40);
      final box = AnchoredPanelLayout(
        low,
        stayBelow: true,
      ).getConstraintsForChild(BoxConstraints.loose(window));
      expect(box.maxHeight, AnchoredPanelLayout.minStayBelowHeight);
      expect(box.isNormalized, isTrue);
    });

    test('x still clamps 16 from the window edges', () {
      const right = Rect.fromLTWH(780, 100, 20, 20);
      final pos = AnchoredPanelLayout(
        right,
        stayBelow: true,
      ).getPositionForChild(window, const Size(300, 100));
      expect(pos.dx, 800 - 300 - 16);
    });

    test('a change of placement relayouts', () {
      expect(
        AnchoredPanelLayout(
          anchor,
          stayBelow: true,
        ).shouldRelayout(AnchoredPanelLayout(anchor)),
        isTrue,
      );
    });
  });

  group('a panel that changes height while open', () {
    // The colour panel at 1280x720: its row is high on the page.
    const screen = Size(1280, 720);
    const row = Rect.fromLTWH(428, 285, 668, 56);

    double top(AnchoredPanelSide side, double height, {Rect at = row}) =>
        AnchoredPanelLayout(
          at,
          side: side,
        ).getPositionForChild(screen, Size(400, height)).dy;

    test('opened below: stays below and moves up only as far as needed', () {
      final side = AnchoredPanelSide();
      expect(top(side, 300), row.bottom + 4);
      expect(top(side, 420), 720 - 16 - 420);
      expect(top(side, 300), row.bottom + 4);
    });

    test('opened above: stays above when it would fit below again', () {
      const low = Rect.fromLTWH(428, 600, 668, 56);
      final side = AnchoredPanelSide();
      expect(top(side, 300, at: low), low.top - 4 - 300);
      expect(top(side, 40, at: low), low.top - 4 - 40);
    });

    test('no room on either side: below, moved up as far as needed', () {
      expect(top(AnchoredPanelSide(), 500), 720 - 16 - 500);
    });
  });

  group('system insets', () {
    const screen = Size(873, 393);
    const system = EdgeInsets.only(top: 30, right: 48);
    const panel = Size(230, 228);

    Offset place(Rect at, {EdgeInsets insets = system, Size child = panel}) =>
        AnchoredPanelLayout(
          at,
          system: insets,
        ).getPositionForChild(screen, child);

    test('keeps clear of a bar on the right', () {
      expect(place(const Rect.fromLTWH(717, 100, 100, 40)).dx, 591);
    });

    test('keeps clear of a bar on the left', () {
      final pos = place(
        const Rect.fromLTWH(0, 100, 100, 40),
        insets: const EdgeInsets.only(left: 48),
      );
      expect(pos.dx, 52);
    });

    test('does not flip over the status bar', () {
      expect(place(const Rect.fromLTWH(600, 255, 100, 40)).dy, 149);
    });

    test('the tallest child starts under the status bar', () {
      const at = Rect.fromLTWH(600, 100, 100, 40);
      final box = AnchoredPanelLayout(
        at,
        system: system,
      ).getConstraintsForChild(BoxConstraints.loose(screen));
      expect(box.maxHeight, 343);
      expect(place(at, child: const Size(230, 343)).dy, 34);
    });

    test('a change of insets relayouts', () {
      expect(
        AnchoredPanelLayout(
          anchor,
          system: system,
        ).shouldRelayout(AnchoredPanelLayout(anchor)),
        isTrue,
      );
    });
  });

  testWidgets('an open panel keeps its side through a resize and a rebuild', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final height = ValueNotifier<double>(200);
    addTearDown(height.dispose);
    late StateSetter rebuild;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showKAnchoredPanel<void>(
              context,
              // Low enough for the grown panel to fit above: a flip is possible.
              anchor: const Rect.fromLTWH(428, 400, 668, 56),
              builder: (_) => StatefulBuilder(
                builder: (_, setState) {
                  rebuild = setState;
                  return ValueListenableBuilder(
                    valueListenable: height,
                    builder: (_, value, _) => SizedBox(
                      key: const ValueKey('panel'),
                      width: 400,
                      height: value,
                    ),
                  );
                },
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    double panelTop() =>
        tester.getTopLeft(find.byKey(const ValueKey('panel'))).dy;
    expect(panelTop(), 460);
    height.value = 360;
    rebuild(() {});
    await tester.pump();
    expect(panelTop(), 720 - 16 - 360);
  });
}
