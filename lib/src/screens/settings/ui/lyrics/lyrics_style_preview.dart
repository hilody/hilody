import 'package:material_ui/material_ui.dart';

import '../../../../lyrics/domain/lyrics_style.dart';
import '../../../../lyrics/ui/style/route_train.dart' show paintRouteTrain;

/// A still drawing of the lines in [style], in the theme's colours, framed
/// for a 5:2 tile.
class LyricsStylePreview extends StatelessWidget {
  const LyricsStylePreview({super.key, required this.style});

  final LyricsStyle style;

  static const Size _size = Size(160, 134);

  /// The part of the drawing a tile shows.
  Rect get _crop => switch (style) {
    LyricsStyle.list => const Rect.fromLTWH(0, 13, 160, 64),
    LyricsStyle.chat => const Rect.fromLTWH(0, 6, 160, 64),
    LyricsStyle.route => const Rect.fromLTWH(0, 8, 160, 64),
    LyricsStyle.code => const Rect.fromLTWH(-12, 18, 184, 74),
    LyricsStyle.dialog => const Rect.fromLTWH(-18, 40, 196, 78),
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final crop = _crop;
    return SizedBox.expand(
      child: FittedBox(
        child: ClipRect(
          child: CustomPaint(
            size: crop.size,
            painter: _Cropped(switch (style) {
              LyricsStyle.list => _ListPainter(scheme),
              LyricsStyle.chat => _ChatPainter(scheme),
              LyricsStyle.route => _RoutePainter(scheme),
              LyricsStyle.code => _CodePainter(scheme),
              LyricsStyle.dialog => _DialogPainter(scheme),
            }, crop.topLeft),
          ),
        ),
      ),
    );
  }
}

/// [drawing] (on its 160 x 134 sheet) with [origin] at the corner.
class _Cropped extends CustomPainter {
  const _Cropped(this.drawing, this.origin);

  final CustomPainter drawing;
  final Offset origin;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(-origin.dx, -origin.dy);
    drawing.paint(canvas, LyricsStylePreview._size);
  }

  @override
  bool shouldRepaint(_Cropped old) =>
      old.origin != origin || drawing.shouldRepaint(old.drawing);
}

void _box(Canvas canvas, Rect rect, double radius, Color color) =>
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      Paint()..color = color,
    );

void _bar(
  Canvas canvas,
  double x,
  double y,
  double width,
  Color color, [
  double height = 5,
]) => _box(canvas, Rect.fromLTWH(x, y, width, height), 2.5, color);

/// Two lines just sung, then the box with its picture and name.
class _DialogPainter extends CustomPainter {
  const _DialogPainter(this.scheme);

  final ColorScheme scheme;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = scheme.onSurface.withValues(alpha: .22);
    _bar(canvas, 14, 16, 80, ink);
    _bar(canvas, 14, 30, 98, ink);
    _box(canvas, const Rect.fromLTWH(8, 72, 144, 52), 10, scheme.primary);
    _box(
      canvas,
      const Rect.fromLTWH(10, 74, 140, 48),
      8,
      scheme.surfaceContainerHigh,
    );
    _box(canvas, const Rect.fromLTWH(16, 50, 30, 30), 7, scheme.primary);
    _box(canvas, const Rect.fromLTWH(52, 66, 50, 12), 5, scheme.primary);
    _bar(canvas, 20, 90, 112, scheme.onSurface);
    _bar(canvas, 20, 104, 70, ink);
  }

  @override
  bool shouldRepaint(_DialogPainter old) => old.scheme != scheme;
}

class _ListPainter extends CustomPainter {
  const _ListPainter(this.scheme);

  final ColorScheme scheme;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = scheme.onSurface.withValues(alpha: .22);
    for (final (y, width) in [
      (16.0, 86.0),
      (32.0, 64.0),
      (82.0, 92.0),
      (98.0, 70.0),
      (114.0, 80.0),
    ]) {
      _bar(canvas, 14, y, width, ink);
    }
    _box(
      canvas,
      const Rect.fromLTWH(8, 46, 144, 24),
      7,
      scheme.onSurface.withValues(alpha: .08),
    );
    _bar(canvas, 14, 55, 112, scheme.primary, 6);
  }

  @override
  bool shouldRepaint(_ListPainter old) => old.scheme != scheme;
}

class _ChatPainter extends CustomPainter {
  const _ChatPainter(this.scheme);

  final ColorScheme scheme;

  /// A bubble with [rows] bars of words; an upcoming one is only outlined.
  void _bubble(
    Canvas canvas,
    Rect rect,
    Color? fill,
    Color ink, {
    int rows = 1,
  }) {
    final shape = RRect.fromRectAndRadius(rect, const Radius.circular(9));
    canvas.drawRRect(
      shape,
      fill != null
          ? (Paint()..color = fill)
          : (Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5
              ..color = scheme.onSurface.withValues(alpha: .38)),
    );
    for (var i = 0; i < rows; i++) {
      _bar(
        canvas,
        rect.left + 9,
        rect.top + 8 + i * 9,
        (rect.width - 18) * (i == rows - 1 && rows > 1 ? .6 : 1),
        ink.withValues(alpha: fill == null ? .45 : .75),
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    for (final (x, y, color) in [
      (8.0, 10.0, scheme.primary),
      (140.0, 38.0, scheme.tertiary),
      (8.0, 76.0, scheme.primary),
    ]) {
      _box(
        canvas,
        Rect.fromLTWH(x, y, 12, 12),
        4,
        color.withValues(alpha: .55),
      );
    }
    _bubble(
      canvas,
      const Rect.fromLTWH(25, 10, 78, 21),
      scheme.surfaceContainerHighest,
      scheme.onSurface,
    );
    _bubble(
      canvas,
      const Rect.fromLTWH(51, 38, 84, 30),
      scheme.tertiary,
      scheme.onTertiary,
      rows: 2,
    );
    for (final (y, width) in [(76.0, 94.0), (102.0, 66.0)]) {
      _bubble(canvas, Rect.fromLTWH(25, y, width, 21), null, scheme.onSurface);
    }
  }

  @override
  bool shouldRepaint(_ChatPainter old) => old.scheme != scheme;
}

class _RoutePainter extends CustomPainter {
  const _RoutePainter(this.scheme);

  final ColorScheme scheme;

  @override
  void paint(Canvas canvas, Size size) {
    const x = 27.0;
    canvas
      ..drawRect(
        const Rect.fromLTRB(x - 2.5, 16, x + 2.5, 72),
        Paint()..color = scheme.primary,
      )
      ..drawRect(
        const Rect.fromLTRB(x - 2.5, 72, x + 2.5, 134),
        Paint()..color = scheme.onSurface.withValues(alpha: .24),
      );
    for (final (y, passed) in [
      (18.0, true),
      (50.0, true),
      (90.0, false),
      (122.0, false),
    ]) {
      canvas
        ..drawCircle(
          Offset(x, y),
          7,
          Paint()..color = passed ? scheme.primary : scheme.onSurfaceVariant,
        )
        ..drawCircle(Offset(x, y), 3.5, Paint()..color = scheme.surface);
    }
    final ink = scheme.onSurface.withValues(alpha: .22);
    for (final (y, width) in [(16.0, 76.0), (88.0, 92.0), (120.0, 64.0)]) {
      _bar(canvas, 48, y, width, ink);
    }
    _bar(canvas, 48, 47, 100, scheme.primary, 6);
    paintRouteTrain(
      canvas,
      Rect.fromCenter(center: const Offset(x, 71), width: 20, height: 20),
      scheme,
    );
  }

  @override
  bool shouldRepaint(_RoutePainter old) => old.scheme != scheme;
}

/// Numbered rows of code: a short name, then the words.
class _CodePainter extends CustomPainter {
  const _CodePainter(this.scheme);

  final ColorScheme scheme;

  @override
  void paint(Canvas canvas, Size size) {
    final quiet = scheme.onSurfaceVariant.withValues(alpha: .5);
    final ink = scheme.onSurface.withValues(alpha: .22);
    _box(
      canvas,
      const Rect.fromLTWH(0, 46, 160, 36),
      0,
      scheme.primary.withValues(alpha: .16),
    );
    _box(canvas, const Rect.fromLTWH(0, 46, 3, 36), 0, scheme.primary);
    for (final (y, width) in [(16.0, 66.0), (32.0, 84.0), (94.0, 72.0)]) {
      _bar(canvas, 10, y, 7, quiet);
      _bar(canvas, 28, y, 26, quiet);
      _bar(canvas, 58, y, width, ink);
    }
    _bar(canvas, 10, 54, 7, quiet);
    _bar(canvas, 28, 54, 26, scheme.secondary);
    _bar(canvas, 40, 68, 84, scheme.onSurface, 6);
    _box(canvas, const Rect.fromLTWH(127, 63, 3, 16), 1, scheme.primary);
  }

  @override
  bool shouldRepaint(_CodePainter old) => old.scheme != scheme;
}
