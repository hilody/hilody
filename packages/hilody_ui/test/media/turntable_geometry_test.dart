import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';

/// The mockup's own numbers (`armGeo`, status bar 24, the unit the width):
/// per width the tube's angle and the stylus at 0, 50 and 100 %.
final _pins = <double, List<(double, double, double)>>{
  360: [
    (1.75718, 238.46, 408.46),
    (1.89235, 193.04, 394.05),
    (2.02555, 150.59, 373.99),
  ],
  393: [
    (1.75233, 262.13, 443.78),
    (1.88708, 212.63, 428.35),
    (2.01981, 166.33, 406.78),
  ],
  412: [
    (1.74991, 275.75, 464.11),
    (1.88446, 223.90, 448.08),
    (2.01696, 175.38, 425.64),
  ],
};

/// Pivot, slab (left, top, width, height) and the stylus's arm, per width.
final _parts = <double, (Offset, Rect, double)>{
  360: (Offset(322.2, 65.8), Rect.fromLTWH(282.6, 28, 72, 136.8), 352.749),
  393: (
    Offset(351.735, 69.265),
    Rect.fromLTWH(308.505, 28, 78.6, 149.34),
    385.084,
  ),
  412: (
    Offset(368.74, 71.26),
    Rect.fromLTWH(323.42, 28, 82.4, 156.56),
    403.701,
  ),
};

TurntableGeometry _at(double width) =>
    TurntableGeometry(width: width, unit: width, topInset: 24);

void main() {
  for (final MapEntry(key: width, value: pins) in _pins.entries) {
    test('the arm at $width matches the mockup', () {
      final g = _at(width);
      for (final (i, (angle, x, y)) in pins.indexed) {
        final fraction = i / 2;
        expect(g.angleOf(fraction), closeTo(angle, 1e-4), reason: '$fraction');
        expect(g.stylusAt(fraction).dx, closeTo(x, 0.02));
        expect(g.stylusAt(fraction).dy, closeTo(y, 0.02));
        expect(g.fractionAt(angle), closeTo(fraction, 1e-3));
      }
      final (pivot, slab, stylusArm) = _parts[width]!;
      expect((g.pivot - pivot).distance, lessThan(0.01));
      expect(g.stylusArm, closeTo(stylusArm, 1e-3));
      expect(g.slab.left, closeTo(slab.left, 0.01));
      expect(g.slab.top, closeTo(slab.top, 0.01));
      expect(g.slab.width, closeTo(slab.width, 0.01));
      expect(g.slab.height, closeTo(slab.height, 0.01));
      expect(g.centre.dx, closeTo(0.162 * width, 1e-9));
      expect(g.radius, closeTo(0.703 * width, 1e-9));
    });
  }

  test('past an end of the song the arm and the place stay there', () {
    final g = _at(360);
    expect(g.angleOf(-1), g.angleOf(0));
    expect(g.angleOf(2), g.angleOf(1));
    expect(g.fractionAt(g.angleOf(0) - 0.5), 0);
    expect(g.fractionAt(g.angleOf(1) + 0.5), 1);
    // Far past the line to the record's centre it does not turn back.
    expect(g.fractionAt(g.angleOf(1) + 1.5), 1);
  });

  // The mockup's `armDraw`: window, limit (stage - 64), unit.
  for (final (width, limit, unit) in const [
    (360.0, 325.0, 271.825),
    (393.0, 416.0, 353.362),
    (393.0, 336.0, 294.75),
    (600.0, 536.0, 462.51),
  ]) {
    test('the unit under a limit of $limit at $width', () {
      final g = TurntableGeometry.fit(
        width: width,
        topInset: 24,
        limit: limit,
      )!;
      expect(g.unit, closeTo(unit, 0.001));
      expect(g.lowest, lessThanOrEqualTo(limit));
    });
  }

  test('with room enough the unit is the width, under three quarters of it '
      'the kind does not fit', () {
    expect(
      TurntableGeometry.fit(width: 360, topInset: 24, limit: 600)!.unit,
      360,
    );
    expect(TurntableGeometry.fit(width: 360, topInset: 24, limit: 266), isNull);
    // Smallest that fits: three quarters of the width.
    expect(
      TurntableGeometry.fit(width: 360, topInset: 24, limit: 301)!.unit,
      270,
    );
  });

  test(
    'a swipe lifts the arm up to 0.6 and the records stand one step apart',
    () {
      expect(turntableSwipeLift(0), 0);
      expect(turntableSwipeLift(-0.1), closeTo(0.25, 1e-9));
      expect(turntableSwipeLift(1), 0.6);
      final g = _at(360);
      // max(width - centre + radius, centre + radius) + 8 % of the width.
      expect(
        turntableStep(g),
        closeTo(360 - 0.162 * 360 + 0.703 * 360 + 28.8, 1e-9),
      );
      // Far enough that the next record is off the screen at rest.
      expect(g.centre.dx + turntableStep(g) - g.radius, greaterThan(360));
      expect(discCoverStep(360, 296), closeTo(180 + 148 + 28.8, 1e-9));
    },
  );
}
