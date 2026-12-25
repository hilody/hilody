import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'k_seek_skin.dart';

/// Width of the soft edge of the played picture at the position.
const double _fade = 16;

/// The scene of a skin over the whole box it gets (the inner band): the rest
/// tile repeated and tinted, the played tile over it up to [progress].
class ScenePainter extends CustomPainter {
  ScenePainter({
    required this.scene,
    required this.restTint,
    required this.progress,
    required this.seekable,
    required this.devicePixelRatio,
  });

  final KSeekScene scene;
  final Color? restTint;

  /// 0..1 over the width.
  final double progress;

  /// False: the rest picture only.
  final bool seekable;
  final double devicePixelRatio;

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
      final x = size.width * progress;
      // The two pieces share one edge on a device pixel, without
      // anti-aliasing: two half covered pixels would leave a faint line.
      final join = math.max(
        0.0,
        ((x - _fade / 2) * devicePixelRatio).roundToDouble() / devicePixelRatio,
      );
      paint.isAntiAlias = false;
      canvas.drawRect(Rect.fromLTRB(0, 0, join, size.height), paint);
      final edge = Rect.fromLTRB(
        join,
        0,
        math.min(size.width, x + _fade / 2),
        size.height,
      );
      canvas
        ..saveLayer(edge, Paint())
        ..drawRect(edge, paint)
        ..drawRect(
          edge,
          Paint()
            ..isAntiAlias = false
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

  /// [draw] with a paint repeating [image] in tiles [tile] wide. The shader
  /// lives only for this paint.
  void _tiled(
    ui.Image image,
    double tile,
    Size size,
    void Function(Paint paint) draw,
  ) {
    final matrix = Float64List(16)
      ..[0] = tile / image.width
      ..[5] = size.height / image.height
      ..[10] = 1
      ..[15] = 1;
    final shader = ui.ImageShader(
      image,
      TileMode.repeated,
      TileMode.clamp,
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
      old.seekable != seekable ||
      old.devicePixelRatio != devicePixelRatio;
}
