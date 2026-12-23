import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import '../../tokens/k_space.dart';

/// Label and hole of the record on the turntable, as shares of the record.
const double turntableLabelShare = 0.526;
const double turntableHoleShare = 0.032;

/// The record: its centre from the stage's left and top edge and its radius,
/// as shares of the stage unit.
const double _centreX = 0.162, _centreY = 0.703, _radius = 0.703;

/// The tonearm: pivot from the right and from the top, tube, head's bend and
/// length, stylus along the head.
const double _pivotRight = 0.105, _pivotY = 0.125, _tube = 0.876;
const double tonearmHeadBend = 27 * math.pi / 180;
const double _head = 0.145, _stylus = 0.115;

/// The stylus's distance from the record's centre, as a share of the radius,
/// at the start and at the end of the song.
const double _rimAt = 0.94, _labelAt = 0.601;

/// The slab under the arm: its centre from the left edge of a stage one unit
/// wide, half its width, its top and bottom.
const double _slabX = 0.885, _slabHalf = 0.1, _slabTop = 0.02;
const double _slabBottom = 0.4;

/// The head's lowest point stays this far above the foot of the stage.
const double turntableFoot = 64;

/// The smallest the stage unit gets, as a share of the width: under it the
/// stylus no longer reaches the record.
const double turntableSmallest = 0.75;

/// Where the record, the slab and the tonearm of the turntable stand, in the
/// coordinates of the stage: a window [width] wide whose top edge is the
/// screen's. Every length is a share of [unit]; the arm and the slab stand
/// from the right edge.
class TurntableGeometry {
  factory TurntableGeometry({
    required double width,
    required double unit,
    required double topInset,
  }) {
    final dy = topInset + KSpace.x1 - _slabTop * unit;
    final pivot = Offset(width - _pivotRight * unit, _pivotY * unit + dy);
    final centre = Offset(_centreX * unit, _centreY * unit);
    final along = _tube * unit + _stylus * unit * math.cos(tonearmHeadBend);
    final off = _stylus * unit * math.sin(tonearmHeadBend);
    return TurntableGeometry._(
      width: width,
      unit: unit,
      topInset: topInset,
      pivot: pivot,
      centre: centre,
      stylusArm: math.sqrt(along * along + off * off),
      bend: math.atan2(off, along),
    );
  }

  const TurntableGeometry._({
    required this.width,
    required this.unit,
    required this.topInset,
    required this.pivot,
    required this.centre,
    required this.stylusArm,
    required this.bend,
  });

  /// The geometry whose head stays above [limit] over the whole song: the unit
  /// is the width, or less where the head would come lower. Null where even
  /// [turntableSmallest] of the width does not fit.
  static TurntableGeometry? fit({
    required double width,
    required double topInset,
    required double limit,
  }) {
    var g = TurntableGeometry(width: width, unit: width, topInset: topInset);
    for (var i = 0; i < 3 && g.lowest > limit; i++) {
      final dy = topInset + KSpace.x1 - _slabTop * g.unit;
      g = TurntableGeometry(
        width: width,
        unit: math.max(
          width * turntableSmallest,
          g.unit * (limit - dy) / (g.lowest - dy),
        ),
        topInset: topInset,
      );
    }
    return g.lowest > limit ? null : g;
  }

  final double width;
  final double unit;
  final double topInset;

  /// The arm turns about this.
  final Offset pivot;

  /// Centre of the record.
  final Offset centre;

  /// From the pivot to the stylus, and the angle between that line and the
  /// tube.
  final double stylusArm;
  final double bend;

  double get radius => _radius * unit;

  double get tube => _tube * unit;
  double get head => _head * unit;
  double get stylusAlongHead => _stylus * unit;

  Rect get record => Rect.fromCircle(center: centre, radius: radius);

  /// The slab under the arm, its ends round.
  Rect get slab => Rect.fromLTWH(
    width - (1 - _slabX + _slabHalf) * unit,
    topInset + KSpace.x1,
    2 * _slabHalf * unit,
    (_slabBottom - _slabTop) * unit,
  );

  double get _toCentre => (centre - pivot).distance;
  double get _centreAngle =>
      math.atan2(centre.dy - pivot.dy, centre.dx - pivot.dx);

  /// The tube's angle (clockwise from the right) at [fraction] of the song.
  double angleOf(double fraction) {
    final r =
        (_rimAt + (_labelAt - _rimAt) * fraction.clamp(0.0, 1.0)) * radius;
    final d = _toCentre;
    final cos = (stylusArm * stylusArm + d * d - r * r) / (2 * stylusArm * d);
    return _centreAngle - math.acos(cos.clamp(-1.0, 1.0)) - bend;
  }

  /// The place in the song of a tube at [angle]; past an end it stays there.
  double fractionAt(double angle) {
    final between = (_centreAngle - angle - bend).clamp(0.0, math.pi);
    final d = _toCentre;
    final r = math.sqrt(
      math.max(
        0,
        stylusArm * stylusArm + d * d - 2 * stylusArm * d * math.cos(between),
      ),
    );
    return ((_rimAt - r / radius) / (_rimAt - _labelAt)).clamp(0.0, 1.0);
  }

  Offset _from(double angle, double length) =>
      pivot + Offset(math.cos(angle), math.sin(angle)) * length;

  /// The stylus at [fraction] of the song.
  Offset stylusAt(double fraction) =>
      _from(angleOf(fraction) + bend, stylusArm);

  /// The end of the tube and the end of the head, at a tube angle of [angle].
  (Offset tubeEnd, Offset headEnd) armAt(double angle) {
    final end = _from(angle, tube);
    final along = angle + tonearmHeadBend;
    return (end, end + Offset(math.cos(along), math.sin(along)) * head);
  }

  /// The lowest point of the head over the whole song.
  double get lowest => math.max(_lowestAt(angleOf(0)), _lowestAt(angleOf(1)));

  double _lowestAt(double angle) =>
      pivot.dy + (stylusArm + 0.3 * head) * math.sin(angle + bend);

  @override
  bool operator ==(Object other) =>
      other is TurntableGeometry &&
      other.width == width &&
      other.unit == unit &&
      other.topInset == topInset;

  @override
  int get hashCode => Object.hash(width, unit, topInset);
}

/// How high the arm is lifted (0 … 1) while the records stand [distance]
/// steps (-1 … 1) from rest.
double turntableSwipeLift(double distance) =>
    math.min(0.6, distance.abs() * 2.5);

/// How far apart the records of the turntable stand in a swipe: at rest the
/// next one is wholly past the screen's edge.
double turntableStep(TurntableGeometry geometry) =>
    math.max(
      geometry.width - geometry.centre.dx + geometry.radius,
      geometry.centre.dx + geometry.radius,
    ) +
    0.08 * geometry.width;

/// The same for the record with the album cover, [side] wide, on a page
/// [width] wide.
double discCoverStep(double width, double side) =>
    width / 2 + side / 2 + 0.08 * width;
