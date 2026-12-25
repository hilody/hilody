import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../history/history_line_metrics.dart';
import 'library_list_scaffold.dart';

/// The bar that starts a day of a dated list: [label] over [stats], and a ⋮
/// at the end.
///
/// Both lines are one line with an ellipsis; the whole text is the header's
/// semantics label, and a tooltip on desktop. The ⋮, a long press and a right
/// click call [onMenu] (Menu key and Shift+F10 too, from the ⋮).
class DayHeaderBar extends StatelessWidget {
  const DayHeaderBar({
    super.key,
    required this.label,
    required this.stats,
    required this.height,
    required this.menuTooltip,
    required this.onMenu,
  });

  final String label;
  final String stats;

  /// `HistoryLineMetrics.of(textTheme, textScaler).dayBar`.
  final double height;
  final String menuTooltip;
  final void Function({required bool viaKeyboard}) onMenu;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget text = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
            height: HistoryLineMetrics.lineHeight,
          ),
        ),
        Text(
          stats,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: HistoryLineMetrics.lineHeight,
          ),
        ),
      ],
    );
    if (FormFactor.of(context) == FormFactor.desktop) {
      text = Tooltip(
        message: '$label · $stats',
        waitDuration: const Duration(milliseconds: 600),
        child: text,
      );
    }
    return KContextRegion(
      onOpen: (at) => onMenu(viaKeyboard: at == null),
      child: SizedBox(
        height: height,
        child: Padding(
          padding: EdgeInsetsDirectional.only(start: libraryBarGutter(context)),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  label: '$label, $stats',
                  excludeSemantics: true,
                  child: text,
                ),
              ),
              KIconButton(
                tooltip: menuTooltip,
                size: KIconSize.sm,
                padding: const EdgeInsets.all(KSpace.x2),
                onPressed: () => onMenu(viaKeyboard: false),
                icon: KIcons.moreVert,
              ),
              SizedBox(width: libraryBarGutter(context) - KSpace.x2),
            ],
          ),
        ),
      ),
    );
  }
}
