import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../layout/form_factor.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_layout.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_chip.dart';
import '../k_gap.dart';
import '../k_focus_ring.dart';
import '../k_icon_button.dart';
import '../k_row_edges.dart';
import '../pro_badge.dart';
import '../../theme/k_row_colors.dart';
import 'k_menu_page.dart';

export 'k_menu_page.dart';

/// Stable identifier for a row across list changes and tile rebinding.
/// Uses explicit [KMenuRow.key] when set; otherwise pairs [KMenuRow.opens]
/// with [KMenuRow.title] so rows sharing a sub-page (or a title) stay distinct.
Object menuRowId(KMenuRow row) => row.key ?? (row.opens, row.title);

/// Debug check: every row of [page] has its own [menuRowId] (two rows with the
/// same sub-page and title need an explicit [KMenuRow.key]).
bool menuRowIdsUnique(KMenuPage page) {
  final ids = <Object>{};
  for (final group in page.groups) {
    for (final row in group) {
      if (!ids.add(menuRowId(row))) return false;
    }
  }
  return true;
}

/// Distinguishes a row's main target from nested buttons and chips.
class MenuRowFocusNode extends FocusNode {}

/// Row widget: icon, texts, badges, trailing button, chips.
class KMenuRowTile extends StatefulWidget {
  const KMenuRowTile({
    super.key,
    required this.row,
    required this.onActivate,
    this.autofocus = false,
    this.onOpen,
    this.onStay,
    this.onRunOver,
    this.onAttachNode,
    this.onDetachNode,
    this.open = false,
  });

  final KMenuRow row;

  /// Called when the row is chosen, with the effect to run.
  final void Function(VoidCallback effect) onActivate;
  final bool autofocus;
  final bool open;
  final VoidCallback? onOpen;
  final ValueChanged<VoidCallback>? onStay;
  final ValueChanged<Future<bool> Function()>? onRunOver;
  final ValueChanged<MenuRowFocusNode>? onAttachNode;
  final ValueChanged<MenuRowFocusNode>? onDetachNode;

  @override
  State<KMenuRowTile> createState() => _KMenuRowTileState();
}

class _KMenuRowTileState extends State<KMenuRowTile> {
  // When the primary target navigates, keep secondary chips accessible.
  late bool _expanded = widget.row.chipsExpanded || widget.row.opens != null;
  final _main = MenuRowFocusNode();

  @override
  void initState() {
    super.initState();
    widget.onAttachNode?.call(_main);
  }

  @override
  void didUpdateWidget(KMenuRowTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (menuRowId(oldWidget.row) != menuRowId(widget.row)) {
      oldWidget.onDetachNode?.call(_main);
      widget.onAttachNode?.call(_main);
    }
  }

  @override
  void dispose() {
    widget.onDetachNode?.call(_main);
    _main.dispose();
    super.dispose();
  }

  void _stay(VoidCallback effect) {
    final run = widget.onStay;
    if (run == null) return effect();
    run(effect);
  }

  @override
  Widget build(BuildContext context) {
    final live = widget.row.on;
    if (live == null) return _tile(context, null);
    return ValueListenableBuilder<bool>(
      valueListenable: live,
      builder: (context, on, _) => _tile(context, on),
    );
  }

  /// A line of the row: follows [live] when set, else shows [fixed].
  Widget _text(ValueListenable<String>? live, String fixed, TextStyle? style) {
    if (live == null) return Text(fixed, style: style);
    return ValueListenableBuilder<String>(
      valueListenable: live,
      builder: (_, text, _) => Text(text, style: style),
    );
  }

  /// The second line: like [_text], but a live value that is empty takes no
  /// line.
  Widget _line(ValueListenable<String>? live, String fixed, TextStyle? style) {
    if (live == null) return Text(fixed, style: style);
    return ValueListenableBuilder<String>(
      valueListenable: live,
      builder: (_, text, _) =>
          text.isEmpty ? const SizedBox.shrink() : Text(text, style: style),
    );
  }

  /// The row drawn for [on] (null = not a live toggle row).
  Widget _tile(BuildContext context, bool? on) {
    final row = widget.row;
    final title = on == true ? row.onTitle ?? row.title : row.title;
    final icon = on == true ? row.onIcon ?? row.icon : row.icon;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final mobile = FormFactor.of(context) == FormFactor.mobile;
    final color = row.danger ? scheme.error : scheme.onSurface;
    final soft = row.danger ? scheme.error : scheme.onSurfaceVariant;
    final brightness = Theme.of(context).brightness;
    final titleStyle = (mobile ? textTheme.bodyLarge : textTheme.bodyMedium)
        ?.copyWith(
          color: row.active
              ? color
              : KRowColors.disabledTitle(
                  scheme,
                  brightness,
                  danger: row.danger,
                ),
        );
    final foldable = row.chips.isNotEmpty;
    final hasTrailingActions = row.trailingActions.isNotEmpty;
    final VoidCallback? tap = !row.active
        ? null
        : row.opens != null
        ? () => widget.onOpen?.call()
        : row.onRunOver != null
        ? () => widget.onRunOver?.call(row.onRunOver!)
        : foldable
        ? () => _stay(() => setState(() => _expanded = !_expanded))
        : on != null && !(row.closesOnTap?.call() ?? false)
        ? () => _stay(row.onTap ?? () {})
        : row.onTap == null && hasTrailingActions
        ? null
        : () => widget.onActivate(row.onTap ?? () {});
    final trailings = <KMenuTrailing>[?row.trailing, ...row.trailingActions];
    final edges = KRowEdgesScope.maybeOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: tap != null || !hasTrailingActions,
          enabled: row.active,
          selected: on,
          hint: row.hint,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: edges.sideGap),
            child: ListenableBuilder(
              listenable: _main,
              builder: (_, child) => KFocusRing(
                focused: _main.hasPrimaryFocus,
                radius: edges.corners(KRadius.md),
                child: child!,
              ),
              child: Material(
                color: scheme.secondaryContainer.withValues(
                  alpha: widget.open ? 1 : 0,
                ),
                borderRadius: edges.corners(KRadius.md),
                child: InkWell(
                  focusNode: _main,
                  hoverColor: scheme.onSurface.withValues(alpha: .08),
                  highlightColor: scheme.onSurface.withValues(alpha: .12),
                  autofocus: widget.autofocus,
                  borderRadius: edges.corners(KRadius.md),
                  onTap: tap,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: mobile
                          ? KLayout.minTarget + KSpace.x1
                          : KLayout.minTarget,
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: edges.axisInset,
                        vertical: KSpace.x1,
                      ),
                      child: Row(
                        children: [
                          if (row.leading != null) ...[
                            row.active
                                ? row.leading!
                                : Opacity(opacity: .5, child: row.leading!),
                            const KGap(KSpace.x4),
                          ] else if (icon != null) ...[
                            Icon(
                              icon,
                              size: KIconSize.md,
                              color: row.active
                                  ? soft
                                  : KRowColors.disabledIcon(scheme, brightness),
                            ),
                            const KGap(KSpace.x4),
                          ],
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _text(row.liveTitle, title, titleStyle),
                                if (row.liveSubtitle != null ||
                                    row.subtitle != null)
                                  _line(
                                    row.liveSubtitle,
                                    row.subtitle ?? '',
                                    (mobile
                                            ? textTheme.bodyMedium
                                            : textTheme.bodySmall)
                                        ?.copyWith(
                                          color: row.active
                                              ? soft
                                              : KRowColors.disabledSubtitle(
                                                  scheme,
                                                  brightness,
                                                  danger: row.danger,
                                                ),
                                        ),
                                  ),
                              ],
                            ),
                          ),
                          if (row.proLabel != null) ...[
                            const KGap(KSpace.x2),
                            row.active
                                ? ProBadge(label: row.proLabel!)
                                : Opacity(
                                    opacity: .5,
                                    child: ProBadge(label: row.proLabel!),
                                  ),
                          ],
                          if (row.shortcutLabel != null) ...[
                            const KGap(KSpace.x2),
                            Text(
                              row.shortcutLabel!,
                              style: textTheme.labelSmall?.copyWith(
                                color: row.active
                                    ? soft
                                    : KRowColors.disabledSubtitle(
                                        scheme,
                                        brightness,
                                        danger: row.danger,
                                      ),
                              ),
                            ),
                          ],
                          if (row.soonLabel != null) ...[
                            const KGap(KSpace.x2),
                            Text(
                              row.soonLabel!,
                              style: textTheme.labelSmall?.copyWith(
                                color: row.active
                                    ? soft
                                    : KRowColors.disabledSubtitle(
                                        scheme,
                                        brightness,
                                        danger: row.danger,
                                      ),
                              ),
                            ),
                          ],
                          for (final t in trailings) ...[
                            const KGap(KSpace.x1),
                            // Each trailing button is its own semantics node,
                            // not merged into the row's.
                            KIconButton(
                              tooltip: t.tooltip,
                              icon: t.icon,
                              onPressed: row.active && t.enabled
                                  ? () => widget.onActivate(t.onPressed)
                                  : null,
                            ),
                          ],
                          if (row.opens != null)
                            Icon(
                              KIcons.chevronRight,
                              color: row.active
                                  ? soft
                                  : KRowColors.disabledIcon(scheme, brightness),
                            ),
                          if (foldable && row.opens == null)
                            Icon(
                              _expanded ? KIcons.expand : KIcons.collapse,
                              color: soft,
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
        if (foldable && _expanded)
          Padding(
            padding: EdgeInsets.fromLTRB(
              icon == null ? KSpace.x4 : KSpace.x4 + KIconSize.md + KSpace.x4,
              0,
              KSpace.x4,
              KSpace.x2,
            ),
            child: Wrap(
              spacing: KSpace.x2,
              runSpacing: KSpace.x2,
              children: [
                for (final chip in row.chips)
                  KChip(
                    label: Text(chip.label),
                    enabled: row.active,
                    onTap: () => widget.onActivate(chip.onTap),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
