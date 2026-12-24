import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/src/widgets/media/arc_geometry.dart';

/// The circle of each width, worked out from its two ends and centre x
/// (centre y = -0.98 W, radius = 0.13 W x sqrt(226) at no spare height).
/// Rows: centre y, radius, lowest point, edge at 24 and at W - 64, then the y
/// of the track's ends and its middle point and length, at rest and out.
const _cases = [
  (
    width: 360.0,
    centre: -352.8,
    radius: 703.5583,
    bottom: 350.7583,
    at24: 350.3887,
    column: 305.1465,
    rest: (left: 335.4440, right: 273.0024, mid: Offset(183.6100, 322.0300)),
    restLength: 317.0594,
    out: (left: 372.3205, right: 328.6207, mid: Offset(185.7290, 359.3331)),
    outLength: 229.1743,
  ),
  (
    width: 393.0,
    centre: -385.14,
    radius: 768.0511,
    bottom: 382.9111,
    at24: 382.4332,
    column: 330.8688,
    rest: (left: 367.4930, right: 298.4438, mid: Offset(200.5424, 352.9318)),
    restLength: 351.0919,
    out: (left: 404.6344, right: 354.4185, mid: Offset(202.5950, 390.2483)),
    outLength: 263.0736,
  ),
  (
    width: 412.0,
    centre: -403.76,
    radius: 805.1834,
    bottom: 401.4234,
    at24: 400.8806,
    column: 345.6567,
    rest: (left: 385.9426, right: 313.0896, mid: Offset(210.2918, 370.7236)),
    restLength: 370.6873,
    out: (left: 423.2178, right: 369.2454, mid: Offset(212.3105, 408.0470)),
    outLength: 282.6001,
  ),
];

Matcher _near(double value) => closeTo(value, 0.001);

void _expectPoint(Offset actual, double x, double y) {
  expect(actual.dx, _near(x));
  expect(actual.dy, _near(y));
}

void main() {
  for (final c in _cases) {
    for (final spare in [0.0, 40.0]) {
      final w = c.width;
      test('$w wide, spare $spare', () {
        final g = ArcGeometry(width: w, spare: spare);
        _expectPoint(g.centre, 0.13 * w, c.centre + spare);
        expect(g.radius, _near(c.radius));
        expect(g.edgeAt(0), _near(0.97 * w + spare));
        expect(g.edgeAt(w), _near(0.77 * w + spare));
        expect(g.edgeAt(24), _near(c.at24 + spare));
        expect(g.edgeAt(w - 64), _near(c.column + spare));
        expect(g.lowestOver(24, w - 80), _near(c.bottom + spare));
        // A span right of the centre is lowest at its left end.
        expect(g.lowestOver(w - 64, w), _near(c.column + spare));
        expect(g.coverHeight, _near(w + spare));
        // Out, the left end is past the centre: the lowest point of the track.
        expect(g.barHeight, _near(c.out.left + spare + 24));

        final rest = g.track(0);
        _expectPoint(rest.point(0), 26, c.rest.left + spare);
        _expectPoint(rest.point(1), w - 26, c.rest.right + spare);
        _expectPoint(rest.point(0.5), c.rest.mid.dx, c.rest.mid.dy + spare);
        expect(rest.length, _near(c.restLength));

        final out = g.track(1);
        _expectPoint(out.point(0), 72, c.out.left + spare);
        _expectPoint(out.point(1), w - 64, c.out.right + spare);
        _expectPoint(out.point(0.5), c.out.mid.dx, c.out.mid.dy + spare);
        expect(out.length, _near(c.outLength));
      });
    }
  }

  test('the clip is the circle within the cover box', () {
    final g = ArcGeometry(width: 360);
    final clip = g.coverClip();
    expect(clip.contains(const Offset(180, 1)), isTrue);
    expect(clip.contains(const Offset(46, 350)), isTrue);
    expect(clip.contains(const Offset(46, 352)), isFalse);
    expect(clip.contains(const Offset(350, 270)), isTrue);
    expect(clip.contains(const Offset(350, 300)), isFalse);
  });

  test('between rest and out the track moves evenly', () {
    final g = ArcGeometry(width: 360);
    final half = g.track(0.5);
    expect(half.radius, _near(g.radius + 3.5));
    expect(half.point(0).dx, _near(49));
    expect(half.point(1).dx, _near(360 - 45));
  });

  test('the band reaches 24 either side of the track', () {
    final track = ArcGeometry(width: 360).track(1);
    final p = track.point(0.5);
    final outward = (p - track.centre) / track.radius;
    expect(track.onBand(p + outward * 23.9), isTrue);
    expect(track.onBand(p - outward * 23.9), isTrue);
    expect(track.onBand(p + outward * 24.1), isFalse);
    expect(track.onBand(p - outward * 24.1), isFalse);
    // Past an end the distance is to the end point.
    expect(track.onBand(track.point(0) + const Offset(-23, 0)), isTrue);
    expect(track.onBand(track.point(0) + const Offset(-25, 0)), isFalse);
  });

  test('fraction to point and back, monotonic in x, 320 to 600 wide', () {
    for (var w = 320.0; w <= 600; w += 7) {
      for (final out in [0.0, 0.3, 1.0]) {
        final track = ArcGeometry(width: w, spare: w % 3 * 20).track(out);
        var lastX = double.negativeInfinity;
        for (var i = 0; i <= 100; i++) {
          final f = i / 100;
          final p = track.point(f);
          expect(p.dx.isFinite && p.dy.isFinite, isTrue, reason: '$w $out $f');
          expect(track.fractionAt(p), _near(f), reason: '$w $out $f');
          expect(track.distanceTo(p), _near(0));
          expect(p.dx, greaterThan(lastX), reason: '$w $out $f');
          lastX = p.dx;
        }
        // Falling left of the centre, rising right of it.
        expect(track.slope(1), lessThan(0));
        if (out == 0) expect(track.slope(0), greaterThan(0));
        expect(track.fractionAt(const Offset(-500, 300)), 0);
        expect(track.fractionAt(Offset(w + 500, 100)), 1);
      }
    }
  });

  test('the drawn path runs from the fraction to the fraction', () {
    final track = ArcGeometry(width: 360).track(0);
    final metric = track.path(0.25, 0.75).computeMetrics().single;
    final from = metric.getTangentForOffset(0)!.position;
    final to = metric.getTangentForOffset(metric.length)!.position;
    expect((from - track.point(0.25)).distance, lessThan(0.5));
    expect((to - track.point(0.75)).distance, lessThan(0.5));
  });
}
