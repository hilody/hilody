import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';

void main() {
  group('KPanelGeometry', () {
    test('interpolates rect, radius and veil with a collapsed card', () {
      const window = Size(393, 873);
      const card = Rect.fromLTWH(12, 720, 369, 64);
      final geometry = KPanelGeometry(
        window: window,
        collapsed: card,
        radiusOpen: 0,
        radiusCollapsed: KRadius.floating.topLeft.x,
      );

      expect(geometry.rectAt(0), card);
      // Side margins and corner radius stay unchanged until cardEdgeCollapseStart.
      expect(geometry.rectAt(0.5).left, card.left);
      expect(geometry.rectAt(0.5).right, card.right);
      expect(geometry.rectAt(0.5).top, closeTo(card.top / 2, 1e-6));
      expect(geometry.rectAt(0.85).left, card.left);
      expect(geometry.rectAt(0.85).right, card.right);
      expect(geometry.rectAt(1), Offset.zero & window);

      expect(geometry.radiusAt(0), KRadius.floating.topLeft.x);
      expect(geometry.radiusAt(0.85), KRadius.floating.topLeft.x);
      expect(
        geometry.radiusAt(0.95),
        closeTo(KRadius.floating.topLeft.x / 2, 1e-6),
      );
      expect(geometry.radiusAt(1), 0);

      expect(geometry.veilAlphaAt(0), 1);
      expect(
        geometry.veilAlphaAt(KPanelFeel.pageFadedInAt / 2),
        closeTo(0.5, 1e-6),
      );
      expect(geometry.veilAlphaAt(KPanelFeel.pageFadedInAt), 0);
      expect(geometry.veilAlphaAt(1), 0);

      expect(geometry.dpPerStep(0), card.top);
      expect(geometry.dpPerStep(1), 785);
      expect(geometry.sheetTopAt(1.5), 480.5);
      expect(geometry.sheetTopAt(2), 88);
      for (final v in [1.5, 2.0]) {
        expect(geometry.rectAt(v), Offset.zero & window);
        expect(geometry.veilAlphaAt(v), 0);
      }
    });

    test(
      'falls back to a zero-height strip at the bottom when no card exists',
      () {
        const window = Size(393, 873);
        final geometry = KPanelGeometry(
          window: window,
          radiusOpen: 0,
          radiusCollapsed: KRadius.floating.topLeft.x,
        );

        const expectedClosed = Rect.fromLTWH(0, 873, 393, 0);
        expect(geometry.rectAt(0), expectedClosed);
        expect(
          geometry.rectAt(0.5),
          Rect.lerp(expectedClosed, Offset.zero & window, 0.5),
        );
        expect(geometry.rectAt(1), Offset.zero & window);
        expect(geometry.dpPerStep(0), window.height);
      },
    );

    test('a narrow collapsed rect widens from the start', () {
      const window = Size(393, 873);
      const pill = Rect.fromLTWH(221, 40, 156, 56);
      const card = Rect.fromLTWH(12, 720, 369, 64);
      KPanelGeometry panel({double? edgeStart, double? travel}) =>
          KPanelGeometry(
            window: window,
            collapsed: edgeStart == null ? card : pill,
            radiusOpen: 0,
            radiusCollapsed: 28,
            edgeStart: edgeStart ?? KPanelFeel.cardEdgeCollapseStart,
            collapsedTravel: travel,
          );

      final fromPill = panel(edgeStart: 0, travel: window.height);
      expect(fromPill.rectAt(0), pill);
      expect(fromPill.rectAt(0.5).left, closeTo(pill.left / 2, 1e-6));
      expect(fromPill.rectAt(0.5).right, closeTo((377 + 393) / 2, 1e-6));
      expect(fromPill.radiusAt(0.5), closeTo(14, 1e-6));
      expect(fromPill.rectAt(1), Offset.zero & window);
      expect(fromPill.dpPerStep(0), window.height);
      expect(fromPill.dpPerStep(1), 785);

      final fromCard = panel();
      expect(fromCard.rectAt(0.5).left, card.left);
      expect(fromCard.rectAt(0.5).right, card.right);
      expect(fromCard.radiusAt(0.5), 28);
      expect(fromCard.dpPerStep(0), card.top);
    });

    test('handles compact (360x640) and wide mobile (1199) windows', () {
      for (final window in const [Size(360, 640), Size(1199, 800)]) {
        final card = Rect.fromLTWH(
          16,
          window.height - 140,
          window.width - 32,
          64,
        );
        final geometry = KPanelGeometry(
          window: window,
          collapsed: card,
          radiusOpen: 0,
          radiusCollapsed: KRadius.floating.topLeft.x,
        );

        expect(geometry.rectAt(0), card);
        expect(geometry.rectAt(1), Offset.zero & window);
        expect(geometry.dpPerStep(0), card.top);
        expect(geometry.dpPerStep(1), window.height - 88);
        expect(geometry.sheetTopAt(1.5), (window.height + 88) / 2);
        expect(geometry.sheetTopAt(2), 88);
        for (final v in [1.5, 2.0]) {
          expect(geometry.rectAt(v), Offset.zero & window);
          expect(geometry.veilAlphaAt(v), 0);
        }
      }
    });
  });
}
