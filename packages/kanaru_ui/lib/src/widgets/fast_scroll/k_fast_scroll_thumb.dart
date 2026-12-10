import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../layout/k_page_bleed.dart';
import '../../tokens/k_space.dart';
import 'k_fast_scroll_bubble.dart';
import 'k_fast_scroll_thumb_gesture.dart';
import 'k_fast_scroll_slider.dart';
import 'k_fast_scroll_thumb_face.dart';
import 'k_fast_scroll_thumb_painter.dart';

/// The mobile fast-scroll thumb, its bubble and its slider semantics. Fills
/// its parent (the scroller's stack) and takes touches only on the thumb
/// itself, and only while it is shown.
class KFastScrollThumb extends StatefulWidget {
  const KFastScrollThumb({
    super.key,
    required this.controller,
    required this.repaint,
    required this.shown,
    required this.minScreens,
    required this.semanticLabel,
    required this.labelAt,
    required this.onHold,
    required this.onTap,
    required this.onReveal,
    required this.onStep,
  });

  final ScrollController controller;

  /// Fires on every scroll update and metrics change.
  final Listenable repaint;
  final ValueListenable<bool> shown;

  /// Shortest list that gets a thumb, in viewport heights.
  final int minScreens;
  final String semanticLabel;

  /// Label of the group at the top (delta 0), after it (1) or before it (-1);
  /// null when the list has no groups there.
  final String? Function(int delta) labelAt;

  /// The finger is on / off the thumb (the scroller keeps it shown).
  final ValueChanged<bool> onHold;
  final VoidCallback onTap;

  /// Assistive focus reached the slider.
  final VoidCallback onReveal;

  /// Screen reader increase (1) / decrease (-1): next / previous group.
  final ValueChanged<int> onStep;

  @override
  State<KFastScrollThumb> createState() => _KFastScrollThumbState();
}

class _KFastScrollThumbState extends State<KFastScrollThumb> {
  final _held = ValueNotifier(false);
  final _dragging = ValueNotifier(false);
  late final Listenable _merged = Listenable.merge([
    widget.repaint,
    widget.shown,
    _held,
    _dragging,
  ]);
  double _y = 0; // top of the thumb now
  double _downY = 0; // where it was when the finger landed
  double _travel = 1;

  ScrollPosition? get _position => widget.controller.positions.length == 1
      ? widget.controller.position
      : null;

  @override
  void dispose() {
    _held.dispose();
    _dragging.dispose();
    super.dispose();
  }

  void _end({required bool dragged, required bool cancelled}) {
    _held.value = false;
    _dragging.value = false;
    widget.onHold(false);
    if (!dragged && !cancelled) widget.onTap();
  }

  /// The thumb is gone (the list got short, the scroller was disabled) while
  /// a finger was on it: its recogniser dies without telling, so end the
  /// hold here, after the frame.
  Widget _gone() {
    if (_held.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _held.value) _end(dragged: true, cancelled: true);
      });
    }
    return const SizedBox.shrink();
  }

  /// The finger sets the thumb's place (not a distance from where the list
  /// was), so the thumb stays under it when the list length changes mid-drag.
  void _drag(double dy) {
    final p = _position;
    if (p == null || _travel <= 0) return;
    final f = ((_downY + dy) / _travel).clamp(0.0, 1.0);
    widget.controller.jumpTo(f * p.maxScrollExtent);
  }

  Map<Type, GestureRecognizerFactory> get _gestures => {
    KFastScrollThumbRecognizer:
        GestureRecognizerFactoryWithHandlers<KFastScrollThumbRecognizer>(
          KFastScrollThumbRecognizer.new,
          (r) => r
            ..onDown = () {
              _downY = _y;
              _held.value = true;
              widget.onHold(true);
            }
            ..onDragStart = () {
              _dragging.value = true;
            }
            ..onDragUpdate = _drag
            ..onEnd = _end,
        ),
  };

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    // The system's own gesture strip (Back) may cover the page's right edge;
    // the page itself may already stop short of the screen edge.
    final shift = math.max(
      0.0,
      MediaQuery.systemGestureInsetsOf(context).right -
          KPageBleed.of(context).right,
    );
    return LayoutBuilder(
      builder: (context, box) => ListenableBuilder(
        listenable: _merged,
        builder: (context, _) {
          final p = _position;
          if (p == null || !p.hasContentDimensions) return _gone();
          final max = p.maxScrollExtent;
          if (max <= 0 || max < (widget.minScreens - 1) * p.viewportDimension) {
            return _gone();
          }
          const hit = KFastScrollThumbMetrics.hitHeight;
          _travel = math.max(0, box.maxHeight - bottom - hit);
          final y = _y = _travel * (p.pixels / max).clamp(0.0, 1.0);
          final shown = widget.shown.value;
          final label = widget.labelAt(0);
          return Stack(
            children: [
              Positioned(
                right: shift,
                top: y,
                width: KFastScrollThumbMetrics.hitWidth,
                height: hit,
                child: KFastScrollSlider(
                  label: widget.semanticLabel,
                  labelAt: widget.labelAt,
                  onStep: widget.onStep,
                  onReveal: widget.onReveal,
                  child: IgnorePointer(
                    ignoring: !shown,
                    child: RawGestureDetector(
                      gestures: _gestures,
                      behavior: HitTestBehavior.opaque,
                      child: KFastScrollThumbFace(
                        shown: shown,
                        held: _held.value,
                      ),
                    ),
                  ),
                ),
              ),
              if (_dragging.value && label != null)
                Positioned(
                  right: shift + KFastScrollThumbMetrics.hitWidth + KSpace.x2,
                  top: y + hit / 2,
                  // The drop's bottom, its sharp corner, sits at the thumb's
                  // middle whatever its height.
                  child: FractionalTranslation(
                    translation: const Offset(0, -1),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth * 0.6),
                      child: KFastScrollBubble(label: label),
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
