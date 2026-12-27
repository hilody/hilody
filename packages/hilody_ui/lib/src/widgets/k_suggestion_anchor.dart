import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../tokens/k_motion.dart';
import 'floating_pill/k_floating_cover.dart';

/// Floats [list] (a `KSuggestionList`) above [child], the box the user types
/// in: as wide as it, 6 above its top edge, and never taller than the room
/// left there.
///
/// It draws in the nearest [Overlay], so the list moves, clips and closes with
/// whatever that overlay covers. There is no barrier: a tap outside the list
/// and the text field calls [onDismiss] and still reaches what is under it; a
/// drag does not.
class KSuggestionAnchor extends StatefulWidget {
  const KSuggestionAnchor({
    super.key,
    required this.list,
    required this.onDismiss,
    required this.child,
  });

  /// Null while there is nothing to suggest.
  final Widget? list;
  final VoidCallback onDismiss;
  final Widget child;

  static const double _gap = 6;

  /// Taken off the free height above [child].
  static const double _margin = 8;

  @override
  State<KSuggestionAnchor> createState() => _KSuggestionAnchorState();
}

class _KSuggestionAnchorState extends State<KSuggestionAnchor>
    with SingleTickerProviderStateMixin {
  final _portal = OverlayPortalController()..show();
  late final _motion = AnimationController(vsync: this, duration: KMotion.fast);

  /// The list on screen: the last one stays while it fades out.
  Widget? _shown;

  /// Presses outside that may still become a tap.
  final _presses = <int, PointerRoute>{};

  /// Dismisses once [down] ends as a tap: lifted without passing the slop. A
  /// drag (scroll, pull) or a cancelled pointer leaves the list open.
  void _awaitTap(PointerDownEvent down) {
    final slop = computeHitSlop(
      down.kind,
      MediaQuery.maybeGestureSettingsOf(context),
    );
    void route(PointerEvent event) {
      final dragged = (event.position - down.position).distance > slop;
      if (event is PointerUpEvent && !dragged) widget.onDismiss();
      if (dragged || event is PointerUpEvent || event is PointerCancelEvent) {
        _drop(down.pointer);
      }
    }

    _presses[down.pointer] = route;
    GestureBinding.instance.pointerRouter.addRoute(down.pointer, route);
  }

  void _drop(int pointer) {
    final route = _presses.remove(pointer);
    if (route != null) {
      GestureBinding.instance.pointerRouter.removeRoute(pointer, route);
    }
  }

  void _dropAll() => _presses.keys.toList().forEach(_drop);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(KSuggestionAnchor old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final still = MediaQuery.disableAnimationsOf(context);
    final list = widget.list;
    // A press belongs to the list it began over, not to the next one.
    if (list == null) _dropAll();
    if (list != null) {
      _shown = list;
      if (still) {
        _motion.value = 1;
      } else {
        _motion.forward();
      }
    } else if (still) {
      _motion.value = 0;
      _shown = null;
    } else if (_shown != null) {
      _motion.reverse().then((_) {
        if (mounted) setState(() => _shown = null);
      });
    }
  }

  @override
  void dispose() {
    _dropAll();
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => KFloatingCover(
    active: widget.list != null,
    child: OverlayPortal.overlayChildLayoutBuilder(
      controller: _portal,
      overlayChildBuilder: _buildList,
      child: widget.child,
    ),
  );

  Widget _buildList(BuildContext context, OverlayChildLayoutInfo info) {
    final list = _shown;
    if (list == null) return const SizedBox.shrink();
    final origin = MatrixUtils.transformPoint(
      info.childPaintTransform,
      Offset.zero,
    );
    final closing = widget.list == null;
    return Stack(
      children: [
        Positioned(
          left: origin.dx,
          width: info.childSize.width,
          bottom: info.overlaySize.height - origin.dy + KSuggestionAnchor._gap,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: math.max(0, origin.dy - KSuggestionAnchor._margin),
            ),
            child: IgnorePointer(
              ignoring: closing,
              child: ExcludeSemantics(
                excluding: closing,
                // In the field's tap group: a tap here keeps the field
                // focused, and one outside both is "outside".
                child: TextFieldTapRegion(
                  onTapOutside: closing ? null : _awaitTap,
                  child: AnimatedBuilder(
                    animation: _motion,
                    builder: (context, child) => Transform.translate(
                      // Slides up as it appears; only fades when it goes.
                      offset: Offset(0, closing ? 0 : 6 * (1 - _motion.value)),
                      child: child,
                    ),
                    child: FadeTransition(opacity: _motion, child: list),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
