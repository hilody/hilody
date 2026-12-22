import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../tokens/k_motion.dart';

/// Floats [list] (a `KSuggestionList`) above [child], the box the user types
/// in: as wide as it, 6 above its top edge, and never taller than the room
/// left there.
///
/// It draws in the nearest [Overlay], so the list moves, clips and closes with
/// whatever that overlay covers. There is no barrier: a tap outside the list
/// and the text field calls [onDismiss] and still reaches what is under it.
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

  /// Room kept free at the top of the overlay.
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
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OverlayPortal.overlayChildLayoutBuilder(
    controller: _portal,
    overlayChildBuilder: _buildList,
    child: widget.child,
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
                  onTapOutside: closing ? null : (_) => widget.onDismiss(),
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
