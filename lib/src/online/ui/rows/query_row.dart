import 'package:flutter/services.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../states/online_icons.dart';

/// Size of the ↖ and × icons: 2/3 of the old 24 dp, the same in every history
/// and suggestion row (user 30/11).
const _actionIconSize = KIconSize.xs;

/// The node of each row under [rows], top to bottom: the leftmost of a row's
/// nodes is the row, not its buttons. The focus tree itself lists buttons
/// before their row, and rows in the order they were attached.
List<FocusNode> rowFocusNodes(
  FocusNode rows,
  Widget? Function(FocusNode) rowOf,
) {
  final found = <Widget, FocusNode>{};
  for (final node in rows.traversalDescendants) {
    final row = rowOf(node);
    if (row == null || !node.canRequestFocus) continue;
    final best = found[row];
    if (best == null || node.rect.left < best.rect.left) found[row] = node;
  }
  return found.values.toList()
    ..sort((a, b) => a.rect.top.compareTo(b.rect.top));
}

/// One query of the input page: a recent search or a suggestion.
///
/// `[icon] query [↖] [×]`. Tap runs the search ([onTap]); ↖ ([onFill]) copies
/// the query into the field; × ([onRemove], recent searches only) drops it.
/// Mobile rows are flat and full width and at least 56 dp tall; desktop rows
/// are rounded, 48 dp, with a hover tint. Keys on a focused row: ↑ ↓ move to
/// the neighbouring row, Delete removes (when [onRemove] is set).
class QueryRow extends StatelessWidget {
  const QueryRow({
    super.key,
    required this.icon,
    required this.query,
    required this.onTap,
    this.onFill,
    this.onRemove,
    this.onUp,
  });

  final IconData icon;
  final String query;
  final VoidCallback onTap;
  final VoidCallback? onFill;
  final VoidCallback? onRemove;

  /// ↑ goes here instead of to the widget above.
  final VoidCallback? onUp;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: desktop ? 48 : 56),
      child: Row(
        children: [
          Expanded(
            child: KPressable(
              radius: desktop ? KRadius.sm : BorderRadius.zero,
              onTap: onTap,
              child: Padding(
                padding: EdgeInsets.only(
                  left: desktop ? KSpace.x3 : KSpace.x4,
                  top: KSpace.x3,
                  bottom: KSpace.x3,
                ),
                child: Row(
                  spacing: KSpace.x4,
                  children: [
                    Icon(icon, color: scheme.onSurfaceVariant),
                    Expanded(
                      child: Text(
                        query,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (onFill != null)
            KIconButton(
              icon: onlineFillQueryIcon,
              tooltip: l10n.onlineRecentFillTooltip,
              semanticLabel: l10n.onlineRecentFillLabel(query),
              onPressed: onFill,
              size: _actionIconSize,
              color: scheme.onSurfaceVariant,
            ),
          if (onRemove != null)
            KIconButton(
              icon: KIcons.close,
              tooltip: l10n.onlineRecentRemoveTooltip,
              semanticLabel: l10n.onlineRecentRemoveLabel(query),
              onPressed: onRemove,
              size: _actionIconSize,
              color: scheme.onSurfaceVariant,
            ),
          const SizedBox(width: KSpace.x1),
        ],
      ),
    );
    return Focus(
      canRequestFocus: false,
      onKeyEvent: (node, event) => _onKey(context, event),
      child: row,
    );
  }

  KeyEventResult _onKey(BuildContext context, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) {
      FocusScope.of(context).focusInDirection(TraversalDirection.down);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      onUp == null
          ? FocusScope.of(context).focusInDirection(TraversalDirection.up)
          : onUp!();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.delete && onRemove != null) {
      onRemove!();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }
}
