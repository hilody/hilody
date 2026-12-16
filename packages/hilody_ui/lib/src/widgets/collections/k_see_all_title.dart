import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../tokens/k_layout.dart';
import '../k_icon_button.dart';

/// Title row of a section or shelf: `titleMedium` w700, one line, a screen
/// reader heading. With [onSeeAll] the title is tappable (kept out of the
/// semantics tree) and a `›` button at the end opens the full list; screen
/// readers and the keyboard reach that button ([seeAllLabel], else
/// [seeAllTooltip], is its spoken label). Without it the row is a plain title.
class KSeeAllTitle extends StatelessWidget {
  const KSeeAllTitle({
    super.key,
    required this.text,
    this.onSeeAll,
    this.seeAllTooltip,
    this.seeAllLabel,
  }) : assert(
         onSeeAll == null || seeAllTooltip != null,
         'a see-all button needs a tooltip',
       );

  final String text;

  /// Opens the full list; null draws a plain title.
  final VoidCallback? onSeeAll;

  /// Tooltip of the `›` button, for example "See all".
  final String? seeAllTooltip;

  /// Spoken label of the `›` button, for example "See all: Albums".
  final String? seeAllLabel;

  @override
  Widget build(BuildContext context) {
    final title = Semantics(
      header: true,
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
    );
    final open = onSeeAll;
    final aligned = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: KLayout.minTarget),
      child: Align(alignment: AlignmentDirectional.centerStart, child: title),
    );
    if (open == null) return aligned;
    return Row(
      children: [
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: open,
            child: aligned,
          ),
        ),
        KIconButton(
          icon: KIcons.chevronRight,
          tooltip: seeAllTooltip!,
          semanticLabel: seeAllLabel,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          onPressed: open,
        ),
      ],
    );
  }
}
