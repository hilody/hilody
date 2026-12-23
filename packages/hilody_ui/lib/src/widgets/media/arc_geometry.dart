import 'dart:math' as math;
import 'dart:ui' show Offset, Path, PathOperation, Rect;

/// Room each side of the arc bar's track that a touch still takes.
const double arcBandHalf = 24;

/// How far past an end of the track its time stands, along the circle.
const double _timeGap = 34;

/// The round lower edge of a cover [width] wide, and the seek track that runs
/// along it.
///
/// The edge is the circle through the left end (0, 0.97 width + [spare]) and
/// the right end (width, 0.20 width higher), its centre at x = 0.13 width.
/// Coordinates are those of the cover's top left corner.
class ArcGeometry {
  factory ArcGeometry({required double width, double spare = 0}) {
    final left = 0.97 * width + spare;
    final right = left - 0.20 * width;
    final x = 0.13 * width;
    final y =
        (x * x + left * left - (width - x) * (width - x) - right * right) /
        (2 * (left - right));
    final radius = Offset(x, left - y).distance;
    return ArcGeometry._(width, spare, Offset(x, y), radius);
  }

  const ArcGeometry._(this.width, this.spare, this.centre, this.radius);

  final double width;

  /// Extra height of the cover; the whole arc sits that much lower.
  final double spare;

  /// Centre of the edge's circle, far above the cover.
  final Offset centre;
  final double radius;

  /// Height of the box the cover is drawn in.
  double get coverHeight => math.max(width + spare, centre.dy + radius + 2);

  /// Height of a box that holds the track when it is out, with its touch band.
  double get barHeight =>
      track(1).point(track(1).bottomFraction).dy + arcBandHalf;

  /// What the cover is clipped to: inside the circle and the box.
  Path coverClip() => Path.combine(
    PathOperation.intersect,
    Path()..addRect(Rect.fromLTWH(0, 0, width, coverHeight)),
    Path()..addOval(Rect.fromCircle(center: centre, radius: radius)),
  );

  /// y of the edge at [x].
  double edgeAt(double x) {
    final dx = x - centre.dx;
    return centre.dy + math.sqrt(math.max(0, radius * radius - dx * dx));
  }

  /// y of the lowest point of the edge from [from] to [to].
  double lowestOver(double from, double to) =>
      edgeAt(centre.dx.clamp(from, to));

  /// The track [out] of the way: 0 rests on the cover (radius − 15, ends 26
  /// from the sides), 1 is past the edge (radius + 22, ends 72 and 64).
  ArcTrack track(double out) {
    final r = radius - 15 + 37 * out;
    final left = 26 + 46 * out;
    final right = width - 26 - 38 * out;
    return ArcTrack._(
      centre,
      r,
      math.asin((left - centre.dx) / r),
      math.asin((right - centre.dx) / r),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ArcGeometry && other.width == width && other.spare == spare;

  @override
  int get hashCode => Object.hash(width, spare);
}

/// One state of the arc's track. Angles are measured at the circle's centre
/// from straight down, growing to the right, so a fraction of the track is a
/// fraction of the angle and of the length.
class ArcTrack {
  const ArcTrack._(this.centre, this.radius, this.start, this.end);

  final Offset centre;
  final double radius;

  /// Angles of the two ends.
  final double start;
  final double end;

  double get length => radius * (end - start);

  double angleOf(double fraction) => start + (end - start) * fraction;

  Offset pointAt(double angle) =>
      centre + Offset(math.sin(angle), math.cos(angle)) * radius;

  Offset point(double fraction) => pointAt(angleOf(fraction));

  /// Direction of travel at [fraction], as a canvas rotation (negative:
  /// rising to the right).
  double slope(double fraction) => -angleOf(fraction);

  /// The fraction whose point is nearest [p].
  double fractionAt(Offset p) {
    final angle = math.atan2(p.dx - centre.dx, p.dy - centre.dy);
    return ((angle - start) / (end - start)).clamp(0.0, 1.0);
  }

  double distanceTo(Offset p) => (p - point(fractionAt(p))).distance;

  bool onBand(Offset p) => distanceTo(p) <= arcBandHalf;

  /// The fraction of the lowest point of the track.
  double get bottomFraction => ((0 - start) / (end - start)).clamp(0.0, 1.0);

  /// Where the time of an end stands: [extra] further than 34 past it.
  double timeAngle({required bool atEnd, double extra = 0}) {
    final past = (_timeGap + extra) / radius;
    return atEnd ? end + past : start - past;
  }

  /// The part from [from] to [to] (fractions) as a path.
  Path path([double from = 0, double to = 1]) => Path()
    ..addArc(
      Rect.fromCircle(center: centre, radius: radius),
      // Canvas angles run clockwise from the right.
      math.pi / 2 - angleOf(from),
      angleOf(from) - angleOf(to),
    );
}
