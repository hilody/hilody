import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_space.dart';
import 'k_fast_scroll_bubble.dart';

/// The desktop scrollbar: always there while the list scrolls, 6 dp wide and
/// 10 dp under the pointer, thumb at least 40 dp. A [RawScrollbar], so thumb
/// drag, track click (one page) and wheel are Flutter's own; this only tells
/// [onDrag] when the thumb is held and thickens on hover.
class KFastScrollBar extends RawScrollbar {
  const KFastScrollBar({
    super.key,
    required ScrollController super.controller,
    required super.child,
    required this.onDrag,
    required this.color,
    required this.heldColor,
  }) : super(
         thumbVisibility: true,
         trackVisibility: true,
         thickness: restThickness,
         minThumbLength: minThumb,
         radius: const Radius.circular(restThickness / 2),
         interactive: true,
         fadeDuration: Duration.zero,
       );

  static const double restThickness = 6;
  static const double hoverThickness = 10;
  static const double minThumb = 40;

  final ValueChanged<bool> onDrag;
  final Color color;
  final Color heldColor;

  @override
  KFastScrollBarState createState() => KFastScrollBarState();
}

class KFastScrollBarState extends RawScrollbarState<KFastScrollBar> {
  bool _hover = false;
  bool _held = false;

  /// Thickness now (6, or 10 under the pointer or while held).
  @visibleForTesting
  double get currentThickness => _hover || _held
      ? KFastScrollBar.hoverThickness
      : KFastScrollBar.restThickness;

  @override
  void updateScrollbarPainter() {
    super.updateScrollbarPainter();
    scrollbarPainter
      ..color = _held ? widget.heldColor : widget.color
      ..trackColor = const Color(0x00000000)
      ..trackBorderColor = const Color(0x00000000)
      ..thickness = currentThickness;
  }

  void _set({bool? hover, bool? held}) {
    final was = _held;
    _hover = hover ?? _hover;
    _held = held ?? _held;
    updateScrollbarPainter();
    if (was != _held) widget.onDrag(_held);
  }

  @override
  void handleThumbPressStart(Offset localPosition) {
    super.handleThumbPressStart(localPosition);
    _set(held: true);
  }

  @override
  void handleThumbPressEnd(Offset localPosition, Velocity velocity) {
    super.handleThumbPressEnd(localPosition, velocity);
    _set(held: false);
  }

  @override
  void handleHover(PointerHoverEvent event) {
    super.handleHover(event);
    _set(
      hover: isPointerOverScrollbar(event.position, event.kind, forHover: true),
    );
  }

  @override
  void handleHoverExit(PointerExitEvent event) {
    super.handleHoverExit(event);
    _set(hover: false);
  }
}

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
  });

  final Listenable repaint;
  final ValueListenable<bool> dragging;

  /// Pixels, max extent and viewport height now; null before layout.
  final ({double pixels, double max, double viewport})? Function() metrics;
  final String? Function() label;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([repaint, dragging]),
    builder: (context, _) {
      final m = metrics();
      final text = label();
      if (!dragging.value || m == null || m.max <= 0 || text == null) {
        return const SizedBox.shrink();
      }
      final length = math.max(
        KFastScrollBar.minThumb,
        m.viewport * m.viewport / (m.viewport + m.max),
      );
      final middle =
          (m.pixels / m.max).clamp(0.0, 1.0) * (m.viewport - length) +
          length / 2;
      return Stack(
        children: [
          Positioned(
            right: KSpace.x6,
            top: middle,
            child: FractionalTranslation(
              translation: const Offset(0, -0.5),
              child: KFastScrollBubble(label: text),
            ),
          ),
        ],
      );
    },
  );
}
