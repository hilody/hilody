import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:kanaru_ui/src/widgets/media/flat_effects_painter.dart';
import 'package:kanaru_ui/src/widgets/media/flat_geometry.dart';
import 'package:kanaru_ui/src/widgets/media/flat_stroke_pattern.dart';
import 'package:kanaru_ui/src/widgets/media/seek_clock.dart';
import 'package:material_ui/material_ui.dart';

import '../support/paint_probe.dart';

FlatStrokePattern _layout(
  KFlatStroke stroke, {
  double thickness = 4,
  double width = 200,
}) => FlatStrokePattern.layout(
  width: width,
  thickness: thickness,
  stroke: stroke,
  centreY: 12,
);

void main() {
  group('pattern geometry', () {
    test('solid has no elements', () {
      expect(_layout(KFlatStroke.solid).elements, isEmpty);
    });

    for (final (thickness, diameter, gap) in [
      (2.0, 3.0, 3.0), // min diameter 3, min gap 3
      (4.0, 4.0, 3.2),
      (8.0, 8.0, 6.4),
    ]) {
      test('dots at thickness $thickness: d $diameter, gap $gap', () {
        final p = _layout(KFlatStroke.dots, thickness: thickness);
        expect(p.elements.length, greaterThan(10));
        for (final r in p.elements) {
          expect(r.width, closeTo(diameter, 1e-9));
          expect(r.height, closeTo(diameter, 1e-9));
          expect(r.center.dy, 12);
          expect(r.left, greaterThanOrEqualTo(0));
          expect(r.right, lessThanOrEqualTo(200.01));
        }
        for (var i = 1; i < p.elements.length; i++) {
          expect(
            p.elements[i].left - p.elements[i - 1].right,
            closeTo(gap, 1e-9),
          );
        }
        // One more dot would not fit.
        expect(p.elements.last.right + gap + diameter, greaterThan(200.01));
      });
    }

    for (final (thickness, length, gap) in [
      (2.0, 8.0, 4.0), // min length 8, min gap 4
      (4.0, 10.0, 4.8),
      (8.0, 20.0, 9.6),
    ]) {
      test('dashes at thickness $thickness: length $length, gap $gap', () {
        final p = _layout(KFlatStroke.dashes, thickness: thickness);
        final all = p.elements;
        expect(all.first.left, 0);
        for (final r in all) {
          expect(r.height, thickness);
          expect(r.center.dy, 12);
          expect(r.right, lessThanOrEqualTo(200.0000001));
        }
        // Whole dashes: every one is full length and the last ends flush.
        for (final r in all) {
          expect(r.width, closeTo(length, 1e-9));
        }
        expect(all.last.right, closeTo(200, 1e-9));
        // The leftover is spread evenly: equal gaps, at least the nominal one,
        // and less than one more dash would need.
        final spread = all[1].left - all[0].right;
        expect(spread, greaterThanOrEqualTo(gap - 1e-9));
        expect(spread, lessThan(gap + (length + gap) / (all.length - 1)));
        for (var i = 0; i < all.length - 1; i++) {
          expect(all[i + 1].left - all[i].right, closeTo(spread, 1e-9));
        }
      });
    }

    test('a track shorter than two dashes keeps one dash cut to its width', () {
      final p = FlatStrokePattern.layout(
        width: 12,
        thickness: 4,
        stroke: KFlatStroke.dashes,
        centreY: 12,
      );
      expect(p.elements.length, 1);
      expect(p.elements.single.width, 10);
      final tiny = FlatStrokePattern.layout(
        width: 6,
        thickness: 4,
        stroke: KFlatStroke.dashes,
        centreY: 12,
      );
      expect(tiny.elements.single.width, 6);
    });

    test('the cache keeps a layout until a measure changes', () {
      final cache = FlatPaintCache();
      final a = cache.patternFor(200, 4, KFlatStroke.dots, 12);
      expect(cache.patternFor(200, 4, KFlatStroke.dots, 12), same(a));
      expect(cache.patternFor(200, 6, KFlatStroke.dots, 12), isNot(same(a)));
    });
  });

  group('picture', () {
    const size = Size(200, 24);
    const red = Color(0xFFFF0000);
    const blue = Color(0xFF0000FF);

    Future<PaintProbe> draw(
      WidgetTester tester, {
      required KFlatLook look,
      double progress = 0.5,
      double energy = 0,
      double time = 0,
      double thickness = 4,
    }) async {
      final clock = SeekClock(tester)
        ..configure(target: energy, usesTime: false, instant: true)
        ..time = time;
      addTearDown(clock.dispose);
      return PaintProbe.of(
        tester,
        FlatSeekPainter(
          progress: progress,
          thickness: thickness,
          look: look,
          primary: red,
          tertiary: blue,
          surface: const Color(0xFFFFFFFF),
          showThumb: false,
          cache: FlatPaintCache(),
          clock: clock,
        ),
        size,
      );
    }

    for (final stroke in [KFlatStroke.dots, KFlatStroke.dashes]) {
      group(stroke.name, () {
        final pattern = _layout(stroke);
        final first = pattern.elements.first;

        testWidgets(
          'played elements are solid, the rest is dimmed, gaps empty',
          (tester) async {
            final p = await draw(tester, look: KFlatLook(stroke: stroke));
            expect(p.red(first.center.dx.floor(), 12), 255);
            final gapX = (first.right + 1).floor();
            expect(p.alpha(gapX, 12), 0, reason: 'between two elements');
            final far = pattern.elements.last;
            expect(
              p.alpha(far.center.dx.floor(), 12),
              inInclusiveRange(30, 0.24 * 255 + 2),
            );
            expect(
              p.alpha(first.center.dx.floor(), 3),
              0,
              reason: 'track only',
            );
          },
        );

        testWidgets('an element at the position is split there', (
          tester,
        ) async {
          final mid = pattern.elements[10];
          final p = await draw(
            tester,
            look: KFlatLook(stroke: stroke),
            progress: mid.center.dx / 200,
          );
          final y = 12;
          expect(p.alpha((mid.center.dx - 1).floor(), y), 255);
          final right = p.alpha((mid.center.dx + 1).floor(), y);
          expect(right, inInclusiveRange(30, 0.24 * 255 + 2));
        });

        testWidgets('the pattern does not move with the progress', (
          tester,
        ) async {
          final early = await draw(
            tester,
            look: KFlatLook(stroke: stroke),
            progress: 0.2,
          );
          final late = await draw(
            tester,
            look: KFlatLook(stroke: stroke),
            progress: 0.8,
          );
          // Right of both positions: only the dimmed rest is drawn.
          for (var x = 170; x < 200; x++) {
            expect(early.alpha(x, 12), late.alpha(x, 12), reason: 'x $x');
          }
        });

        testWidgets('the gradient spans the whole row', (tester) async {
          final p = await draw(
            tester,
            look: KFlatLook(stroke: stroke, played: KFlatPlayed.gradient),
            progress: 1,
          );
          expect(p.red(first.center.dx.floor(), 12), greaterThan(230));
          expect(
            p.blue(pattern.elements.last.center.dx.floor(), 12),
            greaterThan(230),
          );
        });

        testWidgets('the shine runs through the elements, not the gaps', (
          tester,
        ) async {
          // Played 100 wide: the band centre is at x = 50 at time 1.2.
          final p = await draw(
            tester,
            look: KFlatLook(stroke: stroke, effect: KFlatEffect.shine),
            energy: 1,
            time: 1.2,
          );
          final near = pattern.elements.firstWhere((r) => r.center.dx > 48);
          expect(p.green(near.center.dx.floor(), 12), greaterThan(100));
          final gapX = (near.right + 1).floor();
          expect(p.alpha(gapX, 12), 0);
        });
      });
    }

    for (final stroke in [KFlatStroke.dots, KFlatStroke.dashes]) {
      testWidgets(
        '${stroke.name} on the thin track keep played elements whole',
        (tester) async {
          // Thickness 2: dots are still 3 dp circles, taller than the track.
          final thin = _layout(stroke, thickness: 2);
          final el = thin.elements[3];
          final p = await draw(
            tester,
            look: KFlatLook(stroke: stroke, thumb: KSeekThumb.none),
            thickness: 2,
            progress: 0.5,
          );
          final x = el.center.dx.floor();
          expect(p.alpha(x, 12), 255);
          if (stroke == KFlatStroke.dots) {
            // The 3 dp circle spans y 10.5..13.5: rows 10 and 13 are half
            // covered, outside the 2 dp track (y 11..13) a clip would cut.
            expect(p.alpha(x, 10), greaterThan(60));
            expect(p.alpha(x, 13), greaterThan(60));
          }
        },
      );
    }

    testWidgets('solid keeps the single rounded bar', (tester) async {
      final p = await draw(tester, look: const KFlatLook());
      for (final x in [1, 40, 99]) {
        expect(p.red(x, 12), 255, reason: 'x $x');
      }
      expect(p.alpha(150, 12), closeTo(0.24 * 255, 2));
    });
  });

  test('stroke takes part in the look equality', () {
    expect(const KFlatLook(stroke: KFlatStroke.dots), isNot(const KFlatLook()));
    expect(
      const KFlatLook(stroke: KFlatStroke.dots).hashCode,
      const KFlatLook(stroke: KFlatStroke.dots).hashCode,
    );
  });
}
