import 'package:material_ui/material_ui.dart';

import '../icons/k_icons.dart';
import '../tokens/k_icon_size.dart';
import '../tokens/k_space.dart';

/// Inside of a `SelectionActionRow`: the icon, the title with its detail
/// (under it on touch shells, on the same line to the right on desktop or with
/// [detailAtEnd]) and a trailing `›` for navigation. [color] tints the icon and `›` on a card.
class ActionRowContent extends StatelessWidget {
  const ActionRowContent({
    super.key,
    required this.leading,
    required this.title,
    required this.detail,
    required this.desktop,
    required this.detailAtEnd,
    required this.running,
    required this.opensMore,
    required this.color,
  });

  final Widget? leading;
  final Widget title;
  final Widget? detail;
  final bool desktop;
  final bool detailAtEnd;
  final bool running;
  final bool opensMore;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        if (leading != null) ...[
          IconTheme.merge(
            data: IconThemeData(
              color: color ?? scheme.primary,
              size: desktop ? KIconSize.sm : KIconSize.md,
            ),
            child: leading!,
          ),
          SizedBox(width: desktop ? KSpace.x3 : KSpace.x4),
        ],
        Expanded(
          child: detailAtEnd
              // The value takes up to two thirds and wraps inside them.
              ? Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(child: title),
                    if (detail != null) ...[
                      const SizedBox(width: KSpace.x2),
                      Expanded(flex: 2, child: detail!),
                    ],
                  ],
                )
              : desktop
              ? Row(
                  children: [
                    Flexible(child: title),
                    if (detail != null) ...[
                      const SizedBox(width: KSpace.x3),
                      Expanded(child: detail!),
                    ],
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [title, ?detail],
                ),
        ),
        if (running || opensMore) ...[
          const SizedBox(width: KSpace.x2),
          Icon(
            KIcons.chevronRight,
            size: running ? KIconSize.md : KIconSize.sm,
            color: color ?? scheme.onSurfaceVariant,
          ),
        ],
      ],
    );
  }
}
