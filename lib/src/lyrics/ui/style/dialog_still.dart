import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../domain/lyrics.dart';
import 'dialog_art.dart';
import 'dialog_box.dart';
import 'dialog_skin.dart';
import 'dialog_skin_art.dart';

/// Who speaks in the picture: nobody the user has.
const String _speaker = 'Mira Vale';

/// How much of a scene tile stands above the top of the picture, in the two
/// cuts of it: the sky with its moon or sun, and the foot, lifted so that what
/// stands on the ground shows over the box.
const double _sky = 56;
const double _foot = 300;

/// Tones of [_FigurePainter]: the ground and the hair part from the face.
const _tones = (low: 40.0, mid: 120.0, high: 230.0);

/// The still picture of a skin: the top and the foot of its scene, and its box
/// half way through [line], with a figure the app draws as the singer.
class DialogStill extends StatelessWidget {
  const DialogStill({super.key, required this.drawing, required this.line});

  final DialogDrawing drawing;
  final String line;

  /// Some way into [line], at the end of a word.
  String get _typed {
    final space = line.lastIndexOf(' ', line.length * 2 ~/ 3);
    return space <= 0 ? line : line.substring(0, space);
  }

  @override
  Widget build(BuildContext context) {
    final spec = drawing.spec;
    final portrait = spec.portrait;
    final stands = portrait.place == DialogPlace.stand;
    final inside = portrait.place == DialogPlace.inside;
    final text = _typed;
    Widget figure(double side, {double? height, bool stands = false}) {
      final border = DialogPortraitFrame.borderOf(portrait, stands: stands);
      return DialogPortraitFrame(
        picture: _Figure(
          side: math.max(side, height ?? side) - 2 * border,
          cells: portrait.cells,
        ),
        tones: _tones,
        side: side,
        height: height,
        spec: portrait,
        stands: stands,
        inside: inside,
        corner: drawing.corner,
      );
    }

    final face = DialogFace(
      name: _speaker,
      picture: stands
          ? null
          : (side) => figure(
              side,
              height: !inside && portrait.shape == DialogShape.arch
                  ? side + 12
                  : side,
            ),
      inside: inside,
      shape: portrait.shape,
      insideSide: 72,
    );
    final size = 20 * drawing.type.scale;
    final row = (size * drawing.type.height).ceilToDouble();
    // Two rows where the picture stands beside the words.
    final height = inside ? 2 * row : row;
    final chrome = dialogChrome(context, face, spec.frame);
    final rise = face.rise(big: false, scaler: TextScaler.noScaling);
    return ProviderScope(
      child: LayoutBuilder(
        builder: (context, area) {
          final width = area.maxWidth - 2 * KSpace.x2;
          return Stack(
            fit: StackFit.expand,
            children: [
              DialogSkinScene(layers: spec.scene, clock: null, fromTop: _sky),
              // The foot of the tile, fading into its sky.
              ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (bounds) => ui.Gradient.linear(
                  bounds.topCenter,
                  bounds.bottomCenter,
                  const [Colors.transparent, Colors.black],
                  const [.18, .45],
                ),
                child: DialogSkinScene(
                  layers: spec.scene,
                  clock: null,
                  fromTop: _foot,
                ),
              ),
              if (stands)
                Positioned(
                  right: KSpace.x1,
                  bottom: chrome.height + height - 22,
                  child: figure(100, height: 108, stands: true),
                ),
              Positioned(
                left: KSpace.x2,
                right: KSpace.x2,
                bottom: 2,
                child: SizedBox(
                  height: rise + chrome.height + height,
                  child: DialogBox(
                    said: DialogSaid(
                      text: text,
                      words: [
                        LyricWord(
                          Duration.zero,
                          const Duration(seconds: 2),
                          0,
                          text.length,
                        ),
                      ],
                    ),
                    fit: (
                      rows: inside ? 2 : 1,
                      subRows: 0,
                      readingRows: 0,
                      height: height,
                    ),
                    face: face,
                    height: height,
                    width: width - chrome.width,
                    size: size,
                    // Still being typed: no end mark.
                    position: const AlwaysStoppedAnimation(
                      Duration(seconds: 1),
                    ),
                    line: LyricLine(Duration.zero, text),
                    playing: const AlwaysStoppedAnimation(true),
                    drawing: drawing,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The sample singer, in [cells] a side when that is not 0.
class _Figure extends StatefulWidget {
  const _Figure({required this.side, required this.cells});

  final double side;
  final int cells;

  @override
  State<_Figure> createState() => _FigureState();
}

class _FigureState extends State<_Figure> {
  late final ui.Image? _image = widget.cells == 0 ? null : _draw(widget.cells);

  static ui.Image _draw(int cells) {
    final recorder = ui.PictureRecorder();
    const _FigurePainter().paint(
      Canvas(recorder),
      Size.square(cells.toDouble()),
    );
    final picture = recorder.endRecording();
    final image = picture.toImageSync(cells, cells);
    picture.dispose();
    return image;
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: widget.side,
    child: _image == null
        ? const CustomPaint(painter: _FigurePainter())
        : RawImage(
            image: _image,
            fit: BoxFit.fill,
            filterQuality: FilterQuality.none,
          ),
  );
}

/// A head and shoulders on a plain ground, drawn on a 240 square.
class _FigurePainter extends CustomPainter {
  const _FigurePainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 240);
    final paint = Paint()..color = const Color(0xFF2F6F8F);
    canvas.drawRect(const Rect.fromLTWH(0, 0, 240, 240), paint);
    paint.color = const Color(0xFF2B2233);
    canvas.drawOval(const Rect.fromLTRB(46, 18, 194, 174), paint);
    paint.color = const Color(0xFFF4EFE6);
    canvas.drawPath(
      Path()
        ..moveTo(26, 240)
        ..quadraticBezierTo(40, 186, 104, 180)
        ..lineTo(136, 180)
        ..quadraticBezierTo(200, 186, 214, 240)
        ..close(),
      paint,
    );
    paint.color = const Color(0xFFC98A63);
    canvas
      ..drawRect(const Rect.fromLTWH(101, 150, 38, 40), paint)
      ..drawOval(const Rect.fromLTRB(70, 56, 170, 172), paint);
    paint.color = const Color(0xFF2B2233);
    canvas.drawPath(
      Path()
        ..moveTo(66, 108)
        ..quadraticBezierTo(70, 48, 124, 50)
        ..quadraticBezierTo(176, 54, 174, 108)
        ..quadraticBezierTo(150, 74, 110, 78)
        ..quadraticBezierTo(80, 82, 66, 108)
        ..close(),
      paint,
    );
    canvas
      ..drawRect(const Rect.fromLTWH(94, 112, 12, 13), paint)
      ..drawRect(const Rect.fromLTWH(134, 112, 12, 13), paint)
      ..drawRect(const Rect.fromLTWH(106, 146, 28, 6), paint);
  }

  @override
  bool shouldRepaint(_FigurePainter old) => false;
}
