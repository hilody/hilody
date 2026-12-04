import 'package:material_ui/material_ui.dart';

import '../../theme/k_row_colors.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_focus_ring.dart';

/// One tab of [KSecondaryTabBar]: label with a primary underline when
/// [selected]. Only the selected tab is in the Tab order; [onKey] receives the
/// key events of the focused tab. Internal to the bar.
class KSecondaryTab extends StatelessWidget {
  const KSecondaryTab({
    super.key,
    required this.label,
    required this.selected,
    required this.focusNode,
    required this.height,
    required this.onTap,
    required this.onKey,
  });

  final String label;
  final bool selected;
  final FocusNode focusNode;
  final double height;
  final VoidCallback onTap;
  final KeyEventResult Function(KeyEvent) onKey;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final color = selected ? scheme.primary : scheme.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Focus(
        focusNode: focusNode,
        skipTraversal: !selected,
        onKeyEvent: (_, event) => onKey(event),
        child: ListenableBuilder(
          listenable: focusNode,
          builder: (context, _) => KFocusRing(
            focused: focusNode.hasFocus,
            radius: KRadius.sm,
            inset: -2,
            child: InkWell(
              canRequestFocus: false,
              onTap: onTap,
              hoverColor: scheme.onSurface.withValues(
                alpha: KRowColors.hoverAlpha,
              ),
              highlightColor: scheme.onSurface.withValues(
                alpha: KRowColors.pressAlpha,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: 72, minHeight: height),
                child: SizedBox(
                  height: height,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: KSpace.x4),
                    child: Center(
                      child: IntrinsicWidth(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: Center(
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  style: Theme.of(context).textTheme.titleSmall
                                      ?.copyWith(
                                        fontWeight: FontWeight.w500,
                                        color: color,
                                      ),
                                ),
                              ),
                            ),
                            AnimatedContainer(
                              duration: reduce ? Duration.zero : KMotion.fast,
                              height: 3,
                              decoration: BoxDecoration(
                                color: selected
                                    ? scheme.primary
                                    : const Color(0x00000000),
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(3),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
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
