import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../tokens/k_motion.dart';
import '../../tokens/k_space.dart';
import 'k_record_turner.dart';

/// The record is dark in both themes.
const Color _vinylCentre = Color(0xFF18181C);
const Color _vinyl = Color(0xFF09090A);
const Color _vinylRim = Color(0xFF1C1C20);
const Color _edge = Color(0xFF2A2830);
const Color _groove = Color(0x09FFFFFF);
const Color _sheen = Color(0x29FFFFFF);
const Color _hole = Color(0xFFD8D6D4);
const Color _holeShade = Color(0x99000000);
const Color _labelRing = Color(0x80000000);
const Color _shadow = Color(0x66000000);

/// From one groove to the next.
const double _grooveStep = 3;

/// The colour a label keeps while the song is paused.
const double _pausedSaturation = 0.45;

/// A record filling its box (a square): grooves, edge and a streak of light
/// that stands still, [label] in the middle turning with the [KRecordTurner]
/// above, and the hole. The label turns as a layer: a frame of turning paints
/// neither the disc nor the picture again.
class KRecord extends StatelessWidget {
  const KRecord({
    super.key,
    required this.labelShare,
    required this.holeShare,
    required this.label,
  });

  /// Side of the label and of the hole, as shares of the record.
  final double labelShare;
  final double holeShare;

  /// The picture of the label (or the usual placeholder), cut to a circle.
  final Widget label;

  @override
  Widget build(BuildContext context) {
    final turn = KRecordTurner.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        const RepaintBoundary(child: CustomPaint(painter: _DiscPainter())),
        Center(
          child: FractionallySizedBox(
            widthFactor: labelShare,
            heightFactor: labelShare,
            child: RepaintBoundary(
              child: ValueListenableBuilder<double>(
                valueListenable: turn.angle,
                builder: (context, angle, child) =>
                    Transform.rotate(angle: angle, child: child),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: turn.turning ? 1 : _pausedSaturation),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : KMotion.slow,
                  builder: (context, saturation, child) => ColorFiltered(
                    colorFilter: _saturate(saturation),
                    child: child,
                  ),
                  child: RepaintBoundary(child: ClipOval(child: label)),
                ),
              ),
            ),
          ),
        ),
        IgnorePointer(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _SheenPainter(
                labelShare: labelShare,
                holeShare: holeShare,
              ),
            ),
          ),
        ),
      ],
    );
  }

  static ColorFilter _saturate(double s) {
    const r = 0.2126, g = 0.7152, b = 0.0722;
    return ColorFilter.matrix([
      r + (1 - r) * s, g - g * s, b - b * s, 0, 0, //
      r - r * s, g + (1 - g) * s, b - b * s, 0, 0, //
      r - r * s, g - g * s, b + (1 - b) * s, 0, 0, //
      0, 0, 0, 1, 0,
    ]);
  }
}

class _DiscPainter extends CustomPainter {
  const _DiscPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas.drawCircle(
      centre.translate(0, 10),
      r,
      Paint()
        ..color = _shadow
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, KSpace.x3),
    );
    final box = Rect.fromCircle(center: centre, radius: r);
    canvas.drawCircle(
      centre,
      r,
      Paint()
        ..shader = const RadialGradient(
          colors: [_vinylCentre, _vinyl, _vinyl, _vinylRim],
          stops: [0, 0.97, 0.985, 1],
        ).createShader(box),
    );
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = _groove;
    for (var at = 0.5; at < r - 1; at += _grooveStep) {
      canvas.drawCircle(centre, at, groove);
    }
    canvas.drawCircle(centre, r - 0.5, groove..color = _edge);
  }

  @override
  bool shouldRepaint(_DiscPainter old) => false;
}

class _SheenPainter extends CustomPainter {
  const _SheenPainter({required this.labelShare, required this.holeShare});

  final double labelShare;
  final double holeShare;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas.drawCircle(
      centre,
      r * labelShare + 0.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = _labelRing,
    );
    const clear = Color(0x00FFFFFF);
    canvas.drawCircle(
      centre,
      r,
      Paint()
        ..shader = const SweepGradient(
          colors: [_sheen, clear, clear, _sheen, clear, clear, _sheen],
          stops: [0, 0.09, 0.41, 0.5, 0.59, 0.91, 1],
          // From the top left, where the lamp is.
          transform: GradientRotation(-3 * math.pi / 4),
        ).createShader(Rect.fromCircle(center: centre, radius: r)),
    );
    final hole = r * holeShare;
    final box = Rect.fromCircle(center: centre, radius: hole);
    canvas
      ..drawCircle(centre, hole, Paint()..color = _hole)
      ..save()
      ..clipPath(Path()..addOval(box))
      ..drawCircle(
        centre.translate(0, 1),
        hole + 1,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = _holeShade
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_SheenPainter old) =>
      old.labelShare != labelShare || old.holeShare != holeShare;
}
