import 'package:material_ui/material_ui.dart';

/// The thin mark at the position of a bar the keyboard drives. It sits
/// outside a skin's baseline shift, so it stays where the focus ring of the
/// plain bar is (see the waveform band, which draws the same rectangle).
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
  void paint(Canvas canvas, Size size) {
    final at = inset + (size.width - 2 * inset) * progress.clamp(0.0, 1.0);
    canvas.drawRect(
      Rect.fromLTWH(at - 0.75, 2, 1.5, size.height - 4),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(SeekFocusLinePainter old) =>
      old.progress != progress || old.inset != inset || old.color != color;
}
