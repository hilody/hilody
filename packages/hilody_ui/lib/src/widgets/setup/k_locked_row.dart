import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_gap.dart';
import '../../theme/k_row_colors.dart';

/// What a locked row of a customise sheet shows in place of its control: the
/// [label] of the value it is stuck at ("Tắt", "Ảnh của plugin") and the
/// [reason] it cannot be changed, which stays visible.
class KLockedValue {
  const KLockedValue({required this.label, required this.reason});

  final String label;
  final String reason;
}

/// A customise-sheet row the user cannot change, shown instead of hidden: the
/// title at half strength, a rounded chip (`surfaceContainerHigh`) with a lock
/// and the value, and the reason as a `bodySmall` line. It takes no focus and
/// no tap. Semantics: one disabled node, "title: value. reason".
class KLockedRow extends StatelessWidget {
  const KLockedRow({super.key, required this.title, required this.locked});

  final String title;
  final KLockedValue locked;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      enabled: false,
      label: '$title: ${locked.label}',
      hint: locked.reason,
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: KSpace.x2 + 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: text.bodyLarge?.copyWith(
                  color: KRowColors.disabledTitle(
                    scheme,
                    Theme.of(context).brightness,
                  ),
                ),
              ),
              const KGap(KSpace.x2),
              DecoratedBox(
                decoration: ShapeDecoration(
                  color: scheme.surfaceContainerHigh,
                  shape: KShape.of(KRadius.full),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: KSpace.x3,
                    vertical: KSpace.x2,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        KIcons.lockClosed,
                        size: 18,
                        color: scheme.onSurfaceVariant,
                      ),
                      const KGap(KSpace.x2),
                      Flexible(
                        child: Text(
                          locked.label,
                          style: text.labelLarge?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const KGap(KSpace.x2),
              Text(
                locked.reason,
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
