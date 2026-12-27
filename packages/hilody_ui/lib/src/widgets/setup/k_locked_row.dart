import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../theme/k_row_colors.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_space.dart';
import '../k_gap.dart';

/// What a locked row shows in place of its control: the [label] of the value
/// it is stuck at ("Của skin", "Ảnh của skin"), which is also the reason.
class KLockedValue {
  const KLockedValue({required this.label});

  final String label;
}

/// An option the user cannot change, shown instead of hidden, on one line: the
/// title at half strength, a lock and the value. It takes no focus and no tap.
/// Semantics: one disabled node, "title: value".
class KLockedRow extends StatelessWidget {
  const KLockedRow({super.key, required this.title, required this.locked});

  final String title;
  final KLockedValue locked;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.bodyMedium;
    return Semantics(
      container: true,
      enabled: false,
      label: '$title: ${locked.label}',
      child: ExcludeSemantics(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: KSpace.x7 + KSpace.x2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: style?.copyWith(
                    color: KRowColors.disabledTitle(
                      scheme,
                      Theme.of(context).brightness,
                    ),
                  ),
                ),
              ),
              const KGap(KSpace.x2),
              Icon(
                KIcons.lockClosed,
                size: KIconSize.xs,
                color: scheme.onSurfaceVariant,
              ),
              const KGap(KSpace.x1 + 2),
              Flexible(
                child: Text(
                  locked.label,
                  style: style?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
