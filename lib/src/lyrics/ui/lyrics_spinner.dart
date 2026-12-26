import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The lyrics area's one spinner: a ring of [size], a still arc instead of
/// the running one when animations are off. [label] is what a screen reader
/// says for it ("Đang tìm lời…") and what a test finds it by; without a label
/// the spinner is decoration next to text that already says it.
class LyricsSpinner extends StatelessWidget {
  const LyricsSpinner({
    super.key,
    required this.size,
    required this.color,
    this.label,
    this.strokeWidth = 2,
  });

  final double size;
  final Color color;
  final String? label;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) => KSpinner(
    size: size,
    color: color,
    label: label,
    strokeWidth: strokeWidth,
  );
}
