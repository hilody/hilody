import 'package:material_ui/material_ui.dart';

import '../tokens/k_motion.dart';
import '../tokens/k_space.dart';

/// Keeps a fixed-width button in place while a control slides out beside it.
/// When even [minWidth] would not fit, only the button remains available.
class KInlineReveal extends StatelessWidget {
  const KInlineReveal({
    super.key,
    required this.button,
    required this.buttonWidth,
    required this.open,
    required this.minWidth,
    required this.width,
    required this.child,
  });

  final Widget button;
  final double buttonWidth;
  final bool open;
  final double minWidth;
  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final room = constraints.maxWidth - buttonWidth;
      final fits = room >= minWidth;
      final still = MediaQuery.disableAnimationsOf(context);
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TooltipVisibility(
            visible: !open || !fits,
            child: SizedBox(width: buttonWidth, child: button),
          ),
          if (fits)
            TweenAnimationBuilder<double>(
              tween: Tween(end: open ? 1 : 0),
              duration: still ? Duration.zero : KMotion.fast,
              curve: KMotion.emphasizedDecelerate,
              child: SizedBox(width: width.clamp(minWidth, room), child: child),
              builder: (_, t, control) {
                if (t == 0) return const SizedBox.shrink();
                return ClipRect(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: t,
                    heightFactor: 1,
                    child: Transform.translate(
                      offset: Offset((t - 1) * KSpace.x2, 0),
                      child: Opacity(opacity: t, child: control),
                    ),
                  ),
                );
              },
            ),
        ],
      );
    },
  );
}
