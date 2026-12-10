import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_space.dart';
import 'k_fast_scroll_bar.dart';
import 'k_fast_scroll_bubble.dart';

/// The group bubble beside the desktop thumb, while [dragging]. Fills its
/// parent (a stack), follows the thumb's middle and sits [KSpace.x6] left of
/// the right edge.
class KFastScrollBarBubble extends StatelessWidget {
  const KFastScrollBarBubble({
    super.key,
    required this.repaint,
    required this.dragging,
    required this.metrics,
    required this.label,
    required this.padding,
  });

  final Listenable repaint;
  final ValueListenable<bool> dragging;

  /// Pixels, max extent and viewport height now; null before layout.
  final ({double pixels, double max, double viewport})? Function() metrics;
  final String? Function() label;

  /// The padding the bar's track gives up (same value as the bar's).
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([repaint, dragging]),
    builder: (context, _) {
      final m = metrics();
      final text = label();
      if (!dragging.value || m == null || m.max <= 0 || text == null) {
        return const SizedBox.shrink();
      }
      final track = m.viewport - padding.vertical;
      final span = KFastScrollBar.thumbSpan(
        pixels: m.pixels,
        max: m.max,
        viewport: m.viewport,
        track: track,
      );
      final middle = padding.top + span.top + span.length / 2;
      return Stack(
        children: [
          Positioned(
            right: KSpace.x6,
            top: middle,
            child: FractionalTranslation(
              // The sharp corner sits at the thumb's middle.
              translation: const Offset(0, -1),
              child: KFastScrollBubble(label: text),
            ),
          ),
        ],
      );
    },
  );
}
