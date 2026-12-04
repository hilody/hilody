import 'package:material_ui/material_ui.dart';

/// The colour of the keyboard focus line.
Color seekFocusLineColor(ColorScheme scheme) =>
    scheme.onSurface.withValues(alpha: 0.7);

/// Draws the thin mark at x = [at], the one definition of the keyboard focus
/// line (the waveform band and the skinned bar both use it).
void paintSeekFocusLine(Canvas canvas, Size size, double at, Color color) {
  canvas.drawRect(
    Rect.fromLTWH(at - 0.75, 2, 1.5, size.height - 4),
    Paint()..color = color,
  );
}

/// The focus line of a skinned bar, drawn outside the skin's baseline shift
/// so it stays where the plain bar's is.
class SeekFocusLinePainter extends CustomPainter {
  const SeekFocusLinePainter({
    required this.progress,
    required this.inset,
    required this.color,
  });

  final double progress;
  final double inset;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => paintSeekFocusLine(
    canvas,
    size,
    inset + (size.width - 2 * inset) * progress.clamp(0.0, 1.0),
    color,
  );

  @override
  bool shouldRepaint(SeekFocusLinePainter old) =>
      old.progress != progress || old.inset != inset || old.color != color;
}
