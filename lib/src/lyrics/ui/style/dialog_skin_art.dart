import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/domain/package/lyrics_spec.dart';
import 'code_art.dart';
import 'dialog_skin.dart';

/// [value] on a whole device pixel of the box drawn in.
double _snap(double value, double dpr) => (value * dpr).roundToDouble() / dpr;

/// Device pixels a layer drifting [drift] dp a second has slid at [at] of the
/// song.
int dialogDriftPixels(Duration at, double drift, double dpr) =>
    (at.inMicroseconds / Duration.microsecondsPerSecond * drift * dpr).floor();

/// The frame of a skin around the box: the ground filled, then the eight outer
/// pieces of its picture. The middle piece is never drawn, so the words always
/// stand on the ground.
class DialogFramePainter extends CustomPainter {
  const DialogFramePainter({
    required this.frame,
    required this.image,
    required this.fill,
    required this.dpr,
    this.words = EdgeInsets.zero,
  });

  final DialogFrame frame;

  /// Null while it is decoded.
  final ui.Image? image;
  final Color fill;
  final double dpr;

  /// Room around the words: no part of the picture is drawn inside it.
  final EdgeInsets words;

  @override
  void paint(Canvas canvas, Size size) {
    final inset = math.min(frame.inset, frame.slice);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(inset),
        Radius.circular(frame.slice - inset),
      ),
      Paint()..color = fill,
    );
    final image = this.image;
    if (image == null) return;
    final wide = image.width.toDouble();
    final tall = image.height.toDouble();
    // The picture holds two pixels to the dp.
    final cut = math.min(frame.slice * 2, math.min(wide, tall) / 2);
    final side = math.min(frame.slice, size.shortestSide / 2);
    final xs = [0.0, side, size.width - side, size.width];
    final ys = [0.0, side, size.height - side, size.height];
    for (var i = 0; i < 4; i++) {
      xs[i] = _snap(xs[i], dpr);
      ys[i] = _snap(ys[i], dpr);
    }
    final sx = [0.0, cut, wide - cut, wide];
    final sy = [0.0, cut, tall - cut, tall];
    final paint = Paint()
      ..isAntiAlias = false
      ..filterQuality = FilterQuality.medium;
    canvas.save();
    final inner = words.deflateRect(Offset.zero & size);
    if (words != EdgeInsets.zero && !inner.isEmpty) {
      canvas.clipRect(inner, clipOp: ui.ClipOp.difference, doAntiAlias: false);
    }
    for (var row = 0; row < 3; row++) {
      for (var col = 0; col < 3; col++) {
        if (row == 1 && col == 1) continue;
        final source = Rect.fromLTRB(
          sx[col],
          sy[row],
          sx[col + 1],
          sy[row + 1],
        );
        if (source.isEmpty) continue;
        final target = Rect.fromLTRB(
          xs[col],
          ys[row],
          xs[col + 1],
          ys[row + 1],
        );
        final across = col == 1;
        if (frame.edge == DialogFrameEdge.stretch || (!across && row != 1)) {
          canvas.drawImageRect(image, source, target, paint);
          continue;
        }
        // A whole number of tiles, so none is cut at a corner.
        final length = across ? target.width : target.height;
        final tile = (across ? source.width : source.height) / 2;
        final count = math.max(1, (length / tile).round());
        var from = across ? target.left : target.top;
        for (var i = 1; i <= count; i++) {
          final to = _snap(
            (across ? target.left : target.top) + length * i / count,
            dpr,
          );
          canvas.drawImageRect(
            image,
            source,
            across
                ? Rect.fromLTRB(from, target.top, to, target.bottom)
                : Rect.fromLTRB(target.left, from, target.right, to),
            paint,
          );
          from = to;
        }
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(DialogFramePainter old) =>
      old.frame != frame ||
      old.image != image ||
      old.fill != fill ||
      old.dpr != dpr ||
      old.words != words;
}

/// The scene of a skin on the ground of its box: each layer a tile repeated
/// across and standing on the foot of the area, slid by the time of the song.
/// It stands still with [frozen] and with animations off.
class DialogSkinScene extends StatefulWidget {
  const DialogSkinScene({
    super.key,
    required this.layers,
    required this.clock,
    this.frozen = false,
  });

  final List<DialogLayer> layers;

  /// The position in the song; null stands still.
  final ValueListenable<Duration>? clock;

  /// Keeps the layers where they are.
  final bool frozen;

  @override
  State<DialogSkinScene> createState() => _DialogSkinSceneState();
}

class _DialogSkinSceneState extends State<DialogSkinScene> {
  /// Device pixels each layer has slid; it changes only when one moves by a
  /// whole one.
  final _slid = ValueNotifier<List<int>>(const []);
  bool _still = false;
  double _dpr = 1;

  @override
  void initState() {
    super.initState();
    widget.clock?.addListener(_move);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _dpr = MediaQuery.devicePixelRatioOf(context);
    _move();
  }

  @override
  void didUpdateWidget(DialogSkinScene old) {
    super.didUpdateWidget(old);
    if (old.clock != widget.clock) {
      old.clock?.removeListener(_move);
      widget.clock?.addListener(_move);
    }
    _move();
  }

  void _move() {
    if (widget.frozen && _slid.value.length == widget.layers.length) return;
    final at = _still ? null : widget.clock?.value;
    final next = [
      for (final layer in widget.layers)
        at == null ? 0 : dialogDriftPixels(at, layer.drift, _dpr),
    ];
    if (!listEquals(next, _slid.value)) _slid.value = next;
  }

  @override
  void dispose() {
    widget.clock?.removeListener(_move);
    _slid.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final images = [
      for (final layer in widget.layers)
        CodeArtScope.of(
          context,
          dark ? layer.darkImage ?? layer.image : layer.image,
        ),
    ];
    return RepaintBoundary(
      child: ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: CustomPaint(
          size: Size.infinite,
          painter: _ScenePainter(
            images,
            [for (final layer in widget.layers) layer.pixelated],
            _slid,
            _dpr,
          ),
        ),
      ),
    );
  }
}

class _ScenePainter extends CustomPainter {
  _ScenePainter(this.images, this.pixelated, this.slid, this.dpr)
    : super(repaint: slid);

  final List<ui.Image?> images;
  final List<bool> pixelated;
  final ValueListenable<List<int>> slid;
  final double dpr;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final grow = math.max(1.0, size.height / dialogTileHeight);
    final width = _snap(dialogTileWidth * grow, dpr);
    for (var i = 0; i < images.length; i++) {
      final image = images[i];
      if (image == null) continue;
      final height = _snap(width * image.height / image.width, dpr);
      final source = Rect.fromLTWH(
        0,
        0,
        image.width.toDouble(),
        image.height.toDouble(),
      );
      final paint = Paint()
        ..isAntiAlias = false
        ..filterQuality = pixelated[i]
            ? FilterQuality.none
            : FilterQuality.medium;
      final moved = i < slid.value.length ? slid.value[i] / dpr : 0.0;
      for (var x = -(moved % width); x < size.width; x += width) {
        canvas.drawImageRect(
          image,
          source,
          Rect.fromLTWH(x, size.height - height, width, height),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_ScenePainter old) =>
      !listEquals(old.images, images) ||
      !listEquals(old.pixelated, pixelated) ||
      old.dpr != dpr ||
      old.slid != slid;
}

/// The still picture of a skin: its box with [line] on its scene.
class DialogStill extends StatelessWidget {
  const DialogStill({super.key, required this.drawing, required this.line});

  final DialogDrawing drawing;
  final String line;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final frame = drawing.spec.frame;
    final insets = dialogInsets(frame);
    final room = EdgeInsets.symmetric(
      horizontal: insets.side,
      vertical: insets.top,
    );
    final text = Padding(
      padding: room,
      child: Text(
        line,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodyLarge!.copyWith(
          fontSize: 20 * drawing.type.scale,
          fontWeight: drawing.type.weight,
          color: scheme.onSurface,
        ),
      ),
    );
    final box = frame == null
        ? DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              border: Border.all(color: scheme.primary, width: 3),
              borderRadius: const BorderRadius.all(Radius.circular(18)),
            ),
            child: text,
          )
        : CustomPaint(
            painter: DialogFramePainter(
              frame: frame,
              image: CodeArtScope.of(
                context,
                theme.brightness == Brightness.dark
                    ? frame.darkImage ?? frame.image
                    : frame.image,
              ),
              fill: scheme.surfaceContainerHigh,
              dpr: MediaQuery.devicePixelRatioOf(context),
              words: room,
            ),
            child: text,
          );
    return Stack(
      fit: StackFit.expand,
      children: [
        DialogSkinScene(layers: drawing.spec.scene, clock: null),
        Padding(
          padding: const EdgeInsets.all(KSpace.x4),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(width: double.infinity, child: box),
          ),
        ),
      ],
    );
  }
}
