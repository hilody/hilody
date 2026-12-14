import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/src/widgets/anchored_panel_layout.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const window = Size(800, 600);
  const anchor = Rect.fromLTWH(100, 300, 40, 40);

  group('default placement', () {
    test('flips above the anchor when the panel does not fit below', () {
      final layout = AnchoredPanelLayout(anchor);
      final pos = layout.getPositionForChild(window, const Size(200, 400));
      expect(pos.dy, lessThan(anchor.top));
    });

    test('keeps the old child height limit', () {
      final box = AnchoredPanelLayout(
        anchor,
        bottomInset: 10,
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
        bottomInset: 10,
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
}
