import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../tokens/k_space.dart';
import 'arc_geometry.dart';

/// How dark the round cover is at its edge, over the last share of the radius,
/// so the resting seek line shows on a white picture.
const double _rimAlpha = 0.28;
const double _rimFrom = 0.82;

/// Share of a flight over which the rim goes, and comes back on the way in.
const double arcRimSpan = 0.3;

/// The picture of the phone Now Playing page cut to the circle of [geometry].
class ArcCoverClipper extends CustomClipper<Path> {
  const ArcCoverClipper(this.geometry);

  final ArcGeometry geometry;

  @override
  Path getClip(Size size) => geometry.coverClip();

  @override
  bool shouldReclip(ArcCoverClipper old) => old.geometry != geometry;
}

/// The soft shadow under the round edge.
class ArcCoverShadowPainter extends CustomPainter {
  const ArcCoverShadowPainter(this.geometry, this.color);

  final ArcGeometry geometry;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // The whole circle: a path cut at the sides would fade out there. Nothing
    // is drawn above the picture or beside it.
    canvas
      ..save()
      ..clipRect(Rect.fromLTWH(0, 0, size.width, size.height + KSpace.x8))
      ..drawCircle(
        geometry.centre.translate(0, KSpace.x2),
        geometry.radius,
        Paint()
          ..color = color.withValues(alpha: 0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, KSpace.x2),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(ArcCoverShadowPainter old) =>
      old.geometry != geometry || old.color != color;
}

/// The dark rim of the round cover, in the cover's own coordinates.
void paintArcRim(Canvas canvas, ArcGeometry geometry, {double strength = 1}) {
  if (strength <= 0) return;
  canvas.drawPath(
    geometry.coverClip(),
    Paint()
      ..shader =
          RadialGradient(
            colors: [
              Colors.transparent,
              Colors.transparent,
              Colors.black.withValues(alpha: _rimAlpha * strength),
            ],
            stops: const [0, _rimFrom, 1],
          ).createShader(
            Rect.fromCircle(center: geometry.centre, radius: geometry.radius),
          ),
  );
}

class ArcRimPainter extends CustomPainter {
  const ArcRimPainter(this.geometry);

  final ArcGeometry geometry;

  @override
  void paint(Canvas canvas, Size size) => paintArcRim(canvas, geometry);

  @override
  bool shouldRepaint(ArcRimPainter old) => old.geometry != geometry;
}

/// The shape of the cover while it flies between the round edge ([p] = 0) and
/// a rounded rectangle of [radius] ([p] = 1), in a box of [size]. The lower
/// edge flattens as it goes, so neither end jumps.
Path arcFlightPath(
  ArcGeometry geometry,
  Size size,
  double p,
  BorderRadius radius,
) {
  const steps = 32;
  final flat = p.clamp(0.0, 1.0);
  final edge = Path()
    ..moveTo(0, 0)
    ..lineTo(size.width, 0);
  for (var i = steps; i >= 0; i--) {
    final u = i / steps;
    final round = math.min(
      1.0,
      geometry.edgeAt(u * geometry.width) / geometry.coverHeight,
    );
    edge.lineTo(u * size.width, size.height * (round + (1 - round) * flat));
  }
  edge.close();
  return Path.combine(
    PathOperation.intersect,
    Path()..addRRect(radius.toRRect(Offset.zero & size)),
    edge,
  );
}
