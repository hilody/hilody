import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/src/widgets/floating_pill/k_floating_pill_motion.dart';
import 'package:material_ui/material_ui.dart';

// A 400 wide area; a pill with two buttons (156) rests at 16 or 228.
const _atLeft = 16.0;
const _atRight = 228.0;

({KPillSide side, double y, bool tucked}) _release({
  KPillSide side = KPillSide.right,
  double start = _atRight,
  required double x,
  double y = 300,
  double vx = 0,
  double vy = 0,
}) => pillRelease(
  side: side,
  start: start,
  x: x,
  y: y,
  width: 156,
  vx: vx,
  vy: vy,
  areaWidth: 400,
  padding: EdgeInsets.zero,
  top: 8,
  bottom: 700,
);

void main() {
  test('width is 56 + 48 per button + 4', () {
    expect(KPillGeometry.width(2), 156);
    expect(KPillGeometry.width(4), 252);
  });

  test('a release goes to the edge nearest where the throw is heading', () {
    final left = _release(x: 60);
    expect((left.side, left.tucked), (KPillSide.left, false));
    expect(_release(x: 200).side, KPillSide.right);
    // Still right of the middle, but 0.12 s ahead it is left of it.
    expect(_release(x: 140, vx: -600).side, KPillSide.left);
    expect(_release(x: 100, vx: 700).side, KPillSide.right);
    expect(_release(x: 100, y: 300, vy: 1000).y, 420);
  });

  test('pushed 24 past its margin it tucks, 20 past it comes back', () {
    expect(_release(x: _atRight + 20).tucked, false);
    expect(_release(x: _atRight + 24).tucked, true);
    final left = _release(x: _atLeft - 24);
    expect((left.side, left.tucked), (KPillSide.left, true));
    expect(_release(x: _atLeft - 20).tucked, false);
  });

  test('a flick tucks only at the edge the drag began at, mostly sideways', () {
    expect(_release(x: _atRight + 10, vx: 400).tucked, true);
    expect(_release(x: _atRight + 10, vx: 300).tucked, false);
    expect(_release(x: _atRight + 10, vx: 400, vy: 500).tucked, false);
    expect(_release(x: _atRight - 10, vx: -400).tucked, false);
    // Thrown from mid screen: only to the edge.
    expect(_release(start: 100, x: 200, vx: 900).tucked, false);
    final left = _release(
      side: KPillSide.left,
      start: _atLeft,
      x: _atLeft - 10,
      vx: -400,
    );
    expect((left.side, left.tucked), (KPillSide.left, true));
  });

  test(
    'the range is kept under the top inset and above floor and keyboard',
    () {
      ({double top, double bottom}) range({
        double keyboard = 0,
        double? floor,
      }) => pillRange(
        areaHeight: 800,
        padding: const EdgeInsets.only(top: 24, bottom: 20),
        keyboard: keyboard,
        floor: floor,
      );
      expect(range(), (top: 32, bottom: 716));
      expect(range(floor: 700), (top: 32, bottom: 636));
      expect(range(keyboard: 300), (top: 32, bottom: 436));
      expect(range(keyboard: 300, floor: 400), (top: 32, bottom: 336));
      // A floor below the system bar does not push the pill into it.
      expect(range(floor: 800), (top: 32, bottom: 716));
    },
  );

  test('with no room the pill holds the top', () {
    expect(pillClampY(500, 32, 10), 32);
    expect(pillClampY(500, 32, 400), 400);
    expect(pillClampY(0, 32, 400), 32);
  });
}
