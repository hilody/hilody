import 'package:material_ui/material_ui.dart';

import '../../tokens/k_motion.dart';
import '../../tokens/k_space.dart';

/// The drop shown beside the thumb while it is dragged: the label of the
/// group at the top of the list. The sharp corner points at the thumb.
class KFastScrollBubble extends StatelessWidget {
  const KFastScrollBubble({super.key, required this.label});

  final String label;

  static const double size = 64;
  static const double _round = size / 2;
  static const double _point = 4;

  /// One or two characters are set big; longer labels smaller (and the drop
  /// grows wider).
  static const int _bigChars = 2;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final big = label.characters.length <= _bigChars;
    final instant = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: instant ? 1 : 0.8, end: 1),
      duration: instant ? Duration.zero : KMotion.fast,
      curve: Curves.easeOut,
      builder: (context, scale, child) => Transform.scale(
        scale: scale,
        alignment: Alignment.centerRight,
        child: child,
      ),
      child: Semantics(
        // The thumb's slider already speaks the label; the drop is a picture.
        excludeSemantics: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(_round),
              topRight: Radius.circular(_round),
              bottomLeft: Radius.circular(_round),
              bottomRight: Radius.circular(_point),
            ),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: size, minHeight: size),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: KSpace.x4),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: (big ? text.headlineMedium : text.titleLarge)
                      ?.copyWith(
                        color: scheme.onPrimaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Places a [KFastScrollBubble] inside the box it fills: [right] from the
/// right edge, its sharp corner (bottom) at [anchorY], then shifted so the
/// whole drop stays inside the box (a thumb at the top of the list would
/// otherwise push it under the toolbar).
class KFastScrollBubbleSpot extends StatelessWidget {
  const KFastScrollBubbleSpot({
    super.key,
    required this.right,
    required this.anchorY,
    required this.maxWidth,
    required this.label,
  });

  final double right;
  final double anchorY;
  final double maxWidth;
  final String label;

  @override
  Widget build(BuildContext context) => CustomSingleChildLayout(
    delegate: _SpotDelegate(right: right, anchorY: anchorY, maxWidth: maxWidth),
    child: KFastScrollBubble(label: label),
  );
}

class _SpotDelegate extends SingleChildLayoutDelegate {
  const _SpotDelegate({
    required this.right,
    required this.anchorY,
    required this.maxWidth,
  });

  final double right;
  final double anchorY;
  final double maxWidth;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(maxWidth: maxWidth, maxHeight: constraints.maxHeight);

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final room = size.height - childSize.height;
    final top = room <= 0 ? 0.0 : (anchorY - childSize.height).clamp(0.0, room);
    return Offset(size.width - right - childSize.width, top);
  }

  @override
  bool shouldRelayout(_SpotDelegate old) =>
      old.right != right || old.anchorY != anchorY || old.maxWidth != maxWidth;
}
