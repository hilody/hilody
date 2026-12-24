import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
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

/// How far the shadow reaches past the disc: its drop and three sigmas.
const double _shadowDrop = 10;
const double _shadowReach = _shadowDrop + 3 * KSpace.x3;

/// From one groove to the next.
const double _grooveStep = 3;

/// The colour a label keeps while the song is paused.
const double _pausedSaturation = 0.45;

/// What stands still on a record, drawn once: [under] the label (the disc
/// with its grooves, edge and shadow) and [over] it (ring, streak and hole).
/// A live shadow and a hundred circles would be drawn again each frame on a
/// renderer that does not cache them.
class _Face {
  _Face(_FaceKey key)
    : under = _draw(key, const _DiscPainter(), _shadowReach),
      over = _draw(
        key,
        _SheenPainter(labelShare: key.label, holeShare: key.hole),
        0,
      );

  final ui.Image under;
  final ui.Image over;
  int users = 0;

  static ui.Image _draw(_FaceKey key, CustomPainter painter, double reach) {
    final pixels = math.max(1, ((key.side + 2 * reach) * key.ratio).ceil());
    final recorder = ui.PictureRecorder();
    painter.paint(
      Canvas(recorder)
        ..scale(key.ratio)
        ..translate(reach, reach),
      Size.square(key.side),
    );
    final picture = recorder.endRecording();
    final image = picture.toImageSync(pixels, pixels);
    picture.dispose();
    return image;
  }
}

typedef _FaceKey = ({double side, double ratio, double label, double hole});

/// The faces on screen: the records of a row share one.
final _faces = <_FaceKey, _Face>{};

/// How many faces are held, and how many were ever drawn.
@visibleForTesting
int get debugRecordFaces => _faces.length;
@visibleForTesting
int debugRecordDrawings = 0;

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
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => _Record(
      face: (
        side: box.biggest.shortestSide,
        ratio: MediaQuery.devicePixelRatioOf(context),
        label: labelShare,
        hole: holeShare,
      ),
      label: label,
    ),
  );
}

class _Record extends StatefulWidget {
  const _Record({required this.face, required this.label});

  final _FaceKey face;
  final Widget label;

  @override
  State<_Record> createState() => _RecordState();
}

class _RecordState extends State<_Record> {
  late _Face _face;

  static _Face _take(_FaceKey key) {
    final face = _faces.putIfAbsent(key, () {
      debugRecordDrawings++;
      return _Face(key);
    });
    face.users++;
    return face;
  }

  static void _leave(_FaceKey key) {
    final face = _faces[key]!;
    if (--face.users > 0) return;
    _faces.remove(key);
    face.under.dispose();
    face.over.dispose();
  }

  @override
  void didUpdateWidget(_Record old) {
    super.didUpdateWidget(old);
    if (old.face == widget.face) return;
    _face = _take(widget.face);
    _leave(old.face);
  }

  // Taken here, so that dispose never leaves a face it did not take.
  @override
  void initState() {
    super.initState();
    _face = _take(widget.face);
  }

  @override
  void dispose() {
    _leave(widget.face);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final turn = KRecordTurner.of(context);
    final ratio = widget.face.ratio;
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            painter: _FacePainter(_face.under, ratio, _shadowReach),
          ),
        ),
        Center(
          child: FractionallySizedBox(
            widthFactor: widget.face.label,
            heightFactor: widget.face.label,
            child: RepaintBoundary(
              child: ValueListenableBuilder<double>(
                valueListenable: turn.angle,
                builder: (context, angle, child) =>
                    Transform.rotate(angle: angle, child: child),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: turn.turning ? 1 : _pausedSaturation),
                  // Unseen, it takes the colour the flying label has.
                  duration:
                      !turn.seen || MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : KMotion.slow,
                  builder: (context, saturation, child) =>
                      _Saturation(saturation: saturation, child: child),
                  child: RepaintBoundary(child: ClipOval(child: widget.label)),
                ),
              ),
            ),
          ),
        ),
        IgnorePointer(
          child: RepaintBoundary(
            child: CustomPaint(painter: _FacePainter(_face.over, ratio, 0)),
          ),
        ),
      ],
    );
  }
}

/// A [KRecord]'s label away from its record, as in a flight. [strength] is how
/// much of the record it still wears: the paused colour, the ring, the streak
/// of light and the hole. Only [child] turns by [angle].
class KRecordLabel extends StatelessWidget {
  const KRecordLabel({
    super.key,
    required this.labelShare,
    required this.holeShare,
    required this.paused,
    required this.strength,
    this.angle = 0,
    required this.child,
  });

  final double labelShare;
  final double holeShare;
  final bool paused;
  final double strength;
  final double angle;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    clipBehavior: Clip.none,
    children: [
      // Both always there: the picture keeps its state along the way.
      Transform.rotate(
        angle: angle,
        child: _Saturation(
          saturation: paused ? 1 - (1 - _pausedSaturation) * strength : 1,
          child: child,
        ),
      ),
      if (strength > 0)
        Positioned.fill(
          child: IgnorePointer(
            child: Opacity(
              opacity: strength,
              child: CustomPaint(painter: _LabelPainter(labelShare, holeShare)),
            ),
          ),
        ),
    ],
  );
}

/// What [_SheenPainter] draws on and around the label, the box being the label.
class _LabelPainter extends CustomPainter {
  const _LabelPainter(this.labelShare, this.holeShare);

  final double labelShare;
  final double holeShare;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide / labelShare;
    final centre = size.center(Offset.zero);
    canvas
      ..save()
      // With the ring, which lies just outside the label.
      ..clipPath(
        Path()..addOval(
          Rect.fromCircle(center: centre, radius: size.shortestSide / 2 + 1),
        ),
      )
      ..translate(centre.dx - side / 2, centre.dy - side / 2);
    _SheenPainter(
      labelShare: labelShare,
      holeShare: holeShare,
    ).paint(canvas, Size.square(side));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LabelPainter old) =>
      old.labelShare != labelShare || old.holeShare != holeShare;
}

/// [image] pixel for pixel over the box and [reach] around it.
class _FacePainter extends CustomPainter {
  const _FacePainter(this.image, this.ratio, this.reach);

  final ui.Image image;
  final double ratio;
  final double reach;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    final corner = size.center(Offset(-side / 2 - reach, -side / 2 - reach));
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      corner & Size(image.width / ratio, image.height / ratio),
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(_FacePainter old) => old.image != image;
}

/// The child at a [saturation] under 1; at full colour it is painted as it is,
/// with no filter layer, and it is the same child either way.
class _Saturation extends SingleChildRenderObjectWidget {
  const _Saturation({required this.saturation, super.child});

  final double saturation;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSaturation(saturation);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderSaturation).saturation = saturation;
}

class _RenderSaturation extends RenderProxyBox {
  _RenderSaturation(this._saturation);

  double _saturation;
  set saturation(double value) {
    if (value == _saturation) return;
    final filtered = alwaysNeedsCompositing;
    _saturation = value;
    if (alwaysNeedsCompositing != filtered) markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => child != null && _saturation < 1;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_saturation >= 1) {
      layer = null;
      super.paint(context, offset);
      return;
    }
    const r = 0.2126, g = 0.7152, b = 0.0722;
    final s = _saturation;
    layer = context.pushColorFilter(
      offset,
      ColorFilter.matrix([
        r + (1 - r) * s, g - g * s, b - b * s, 0, 0, //
        r - r * s, g + (1 - g) * s, b - b * s, 0, 0, //
        r - r * s, g - g * s, b + (1 - b) * s, 0, 0, //
        0, 0, 0, 1, 0,
      ]),
      super.paint,
      oldLayer: layer as ColorFilterLayer?,
    );
  }
}

class _DiscPainter extends CustomPainter {
  const _DiscPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas.drawCircle(
      centre.translate(0, _shadowDrop),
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
