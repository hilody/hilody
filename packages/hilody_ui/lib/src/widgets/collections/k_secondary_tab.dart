import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../theme/k_row_colors.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_focus_ring.dart';

/// Height of the shared underline.
const double kSecondaryUnderline = 3;

/// One tab of [KSecondaryTabBar]: the label, `primary` in proportion to how
/// near [position] is to this tab ([index]). The underline is not drawn here:
/// the bar draws one shared underline under [markKey]'s box. Only the
/// selected tab is in the Tab order; [onKey] receives the key events of the
/// focused tab. Internal to the bar.
class KSecondaryTab extends StatelessWidget {
  const KSecondaryTab({
    super.key,
    required this.label,
    required this.index,
    required this.position,
    required this.markKey,
    required this.selected,
    required this.focusNode,
    required this.height,
    required this.onTap,
    required this.onKey,
  });

  final String label;
  final int index;

  /// Fractional index of the shown tab (see `KSecondaryTabBar.position`).
  final ValueListenable<double> position;

  /// Key of the box the bar underlines (the label's width).
  final GlobalKey markKey;
  final bool selected;
  final FocusNode focusNode;
  final double height;
  final VoidCallback onTap;
  final KeyEventResult Function(KeyEvent) onKey;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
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
                        key: markKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: Center(
                                child: ValueListenableBuilder<double>(
                                  valueListenable: position,
                                  builder: (context, p, _) => Text(
                                    label,
                                    maxLines: 1,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall
                                        ?.copyWith(
                                          fontWeight: FontWeight.w500,
                                          color: Color.lerp(
                                            scheme.onSurfaceVariant,
                                            scheme.primary,
                                            (1 - (p - index).abs()).clamp(
                                              0.0,
                                              1.0,
                                            ),
                                          ),
                                        ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: kSecondaryUnderline),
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
