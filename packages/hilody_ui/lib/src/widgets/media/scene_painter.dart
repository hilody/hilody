import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'k_seek_skin.dart';

/// Width of the soft edge of the played picture at the position.
const double _fade = 16;

/// [draw] with a paint repeating [image] along [axis] in tiles [tile] big,
/// moved [shift] along it. The shader lives only for this call.
void withSkinTiles(
  ui.Image image, {
  required Size tile,
  Axis axis = Axis.horizontal,
  double shift = 0,
  required void Function(Paint paint) draw,
}) {
  final across = axis == Axis.horizontal;
  final matrix = Float64List(16)
    ..[0] = tile.width / image.width
    ..[5] = tile.height / image.height
    ..[10] = 1
    ..[12] = across ? shift : 0
    ..[13] = across ? 0 : shift
    ..[15] = 1;
  final shader = ui.ImageShader(
    image,
    across ? TileMode.repeated : TileMode.clamp,
    across ? TileMode.clamp : TileMode.repeated,
    matrix,
    filterQuality: FilterQuality.medium,
  );
  draw(
    Paint()
      ..shader = shader
      ..filterQuality = FilterQuality.medium,
  );
  shader.dispose();
}

/// The scene of a skin over the whole box it gets (the inner band): the rest
/// tile repeated and tinted, the played tile over it up to [progress].
class ScenePainter extends CustomPainter {
  ScenePainter({
    required this.scene,
    required this.restTint,
    required this.progress,
    required this.seekable,
  });

  final KSeekScene scene;
  final Color? restTint;

  /// 0..1 over the width.
  final double progress;

  /// False: the rest picture only.
  final bool seekable;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || _disposed(scene.rest) || _disposed(scene.played)) {
      return;
    }
    // Whole tiles only: stretched a little rather than cut at the end.
    final tiles = math.max(1, (size.width / scene.tileWidth).round());
    final tile = size.width / tiles;
    _tiled(scene.rest, tile, size, (paint) {
      paint.colorFilter = skinTintFilter(restTint);
      canvas.drawRect(Offset.zero & size, paint);
    });
    if (!seekable || progress <= 0) return;
    _tiled(scene.played, tile, size, (paint) {
      if (progress >= 1) {
        canvas.drawRect(Offset.zero & size, paint);
        return;
      }
      // One layer and one draw of the picture, so the soft edge has no seam.
      // drawPaint has no edge of its own that could leave a sliver.
      final x = size.width * progress;
      final shown = Rect.fromLTRB(
        0,
        0,
        math.min(size.width, x + _fade / 2),
        size.height,
      );
      canvas
        ..saveLayer(shown, Paint())
        ..drawRect(shown, paint)
        ..drawPaint(
          Paint()
            ..blendMode = BlendMode.dstIn
            ..shader = ui.Gradient.linear(
              Offset(x - _fade / 2, 0),
              Offset(x + _fade / 2, 0),
              const [Color(0xFFFFFFFF), Color(0x00FFFFFF)],
            ),
        )
        ..restore();
    });
  }

  void _tiled(
    ui.Image image,
    double tile,
    Size size,
    void Function(Paint paint) draw,
  ) => withSkinTiles(image, tile: Size(tile, size.height), draw: draw);

  /// Only asserting builds can tell; the owner disposes after the last use.
  static bool _disposed(ui.Image image) {
    var disposed = false;
    assert(() {
      disposed = image.debugDisposed;
      return true;
    }());
    return disposed;
  }

  @override
  bool shouldRepaint(ScenePainter old) =>
      !identical(old.scene.rest, scene.rest) ||
      !identical(old.scene.played, scene.played) ||
      old.scene.tileWidth != scene.tileWidth ||
      old.restTint != restTint ||
      old.progress != progress ||
      old.seekable != seekable;
}
