import 'package:material_ui/material_ui.dart';

import '../../tokens/k_shape.dart';
import '../k_pressable.dart';

/// One cell of the jump grid: a letter, or a group with its count line.
class KFastScrollTile extends StatelessWidget {
  const KFastScrollTile({
    super.key,
    required this.label,
    required this.count,
    required this.enabled,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String? count;
  final bool enabled;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final fg = selected ? scheme.onSecondaryContainer : scheme.onSurface;
    final hasCount = count != null;
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      enabled: enabled,
      selected: selected,
      label: hasCount ? '$label, $count' : label,
      onTap: enabled ? onTap : null,
      child: Opacity(
        opacity: enabled ? 1 : 0.32,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: selected
                ? scheme.secondaryContainer
                : scheme.surfaceContainerHigh,
            shape: KShape.of(KRadius.sm),
          ),
          child: KPressable(
            radius: KRadius.sm,
            onTap: enabled ? onTap : null,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    maxLines: hasCount ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: (hasCount ? text.bodyMedium : text.titleMedium)
                        ?.copyWith(color: fg, fontWeight: FontWeight.w700),
                  ),
                  if (hasCount)
                    Text(
                      count!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(
                        color: selected
                            ? scheme.onSecondaryContainer
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
