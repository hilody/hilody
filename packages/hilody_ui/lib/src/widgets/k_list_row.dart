import 'package:material_ui/material_ui.dart';

import '../tokens/k_layout.dart';
import '../tokens/k_shape.dart';
import '../tokens/k_space.dart';
import '../tokens/k_icon_size.dart';
import '../theme/k_row_colors.dart';
import 'k_gap.dart';
import 'k_inset_shape.dart';
import 'k_row_edges.dart';

/// Floating tonal row (settings items, menu entries). At least 48 dp tall;
/// dimmed and inert when [enabled] is false (items marked "coming soon").
/// With [dense] it is a dropdown row instead: 40 dp tall, no fill of its own,
/// a 36 dp rounded tint for hover, press, focus and [selected].
class KListRow extends StatelessWidget {
  const KListRow({
    super.key,
    required this.title,
    this.leading,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.enabled = true,
    this.selected = false,
    this.autofocus = false,
    this.dense = false,
  });

  final Widget? leading;
  final Widget title;
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool enabled;
  final bool selected;

  /// Takes focus as soon as its scope does (a menu opened with the keyboard).
  final bool autofocus;

  /// A row of a dropdown panel (the dropdown sizes of `SelectionRow.dense`):
  /// 40 dp tall with a 36 dp visible shape, `bodyMedium` text, 20 dp icons,
  /// and no fill while it is not [selected].
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final edges = KRowEdgesScope.maybeOf(context);
    if (dense) return _buildDense(context, scheme, textTheme, edges);
    final disabledTitle = KRowColors.disabledTitle(
      scheme,
      Theme.of(context).brightness,
      selected: selected,
    );
    final disabledSubtitle = KRowColors.disabledSubtitle(
      scheme,
      Theme.of(context).brightness,
      selected: selected,
    );
    return Semantics(
      button: onTap != null,
      enabled: enabled,
      selected: selected,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: edges.sideGap),
        child: Material(
          color: selected
              ? scheme.secondaryContainer
              : scheme.surfaceContainerLow,
          shape: KShape.of(edges.corners(KRadius.md)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            autofocus: autofocus && enabled,
            onTap: enabled ? onTap : null,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: KLayout.minTarget),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: KSpace.x4 + edges.contentExtra,
                  vertical: KSpace.x2,
                ),
                child: Row(
                  children: [
                    if (leading != null) ...[
                      IconTheme.merge(
                        data: IconThemeData(
                          color: enabled
                              ? scheme.onSurfaceVariant
                              : KRowColors.disabledIcon(
                                  scheme,
                                  Theme.of(context).brightness,
                                ),
                        ),
                        child: enabled || leading is Icon
                            ? leading!
                            : Opacity(opacity: .5, child: leading!),
                      ),
                      const KGap(KSpace.x4),
                    ],
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          DefaultTextStyle.merge(
                            style: textTheme.bodyLarge?.copyWith(
                              color: enabled ? null : disabledTitle,
                            ),
                            child: title,
                          ),
                          if (subtitle != null)
                            DefaultTextStyle.merge(
                              style: textTheme.bodySmall?.copyWith(
                                color: enabled
                                    ? scheme.onSurfaceVariant
                                    : disabledSubtitle,
                              ),
                              child: subtitle!,
                            ),
                        ],
                      ),
                    ),
                    if (trailing != null) ...[
                      const KGap(KSpace.x3),
                      enabled
                          ? trailing!
                          : Opacity(opacity: .5, child: trailing!),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Transparent band above and below the visible shape of a dense row; it
  /// still takes taps.
  static const double _denseBand =
      (KLayout.dropdownRowHeight - KLayout.dropdownRowVisible) / 2;

  Widget _buildDense(
    BuildContext context,
    ColorScheme scheme,
    TextTheme textTheme,
    KRowEdges? edges,
  ) {
    final corners = edges.corners(KRadius.md);
    return Semantics(
      button: onTap != null,
      enabled: enabled,
      selected: selected,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: edges.sideGap),
        child: Stack(
          children: [
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: _denseBand),
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: KShape.of(corners),
                    color: selected ? scheme.secondaryContainer : null,
                  ),
                ),
              ),
            ),
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                customBorder: KInsetShape(KShape.of(corners), _denseBand),
                hoverColor: scheme.onSurface.withValues(alpha: 0.08),
                focusColor: scheme.onSurface.withValues(alpha: 0.10),
                highlightColor: scheme.onSurface.withValues(alpha: 0.10),
                autofocus: autofocus && enabled,
                onTap: enabled ? onTap : null,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: KLayout.dropdownRowHeight,
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: KSpace.x3 + edges.contentExtra,
                      vertical: _denseBand,
                    ),
                    child: IconTheme.merge(
                      data: IconThemeData(
                        color: enabled
                            ? scheme.onSurfaceVariant
                            : KRowColors.disabledIcon(
                                scheme,
                                Theme.of(context).brightness,
                              ),
                        size: KIconSize.sm,
                      ),
                      child: Row(
                        children: [
                          if (leading != null) ...[
                            enabled || leading is Icon
                                ? leading!
                                : Opacity(opacity: .5, child: leading!),
                            const KGap(KSpace.x3),
                          ],
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                DefaultTextStyle.merge(
                                  style: textTheme.bodyMedium?.copyWith(
                                    color: enabled
                                        ? scheme.onSurface
                                        : KRowColors.disabledTitle(
                                            scheme,
                                            Theme.of(context).brightness,
                                            selected: selected,
                                          ),
                                  ),
                                  child: title,
                                ),
                                if (subtitle != null)
                                  DefaultTextStyle.merge(
                                    style: textTheme.bodySmall?.copyWith(
                                      color: enabled
                                          ? scheme.onSurfaceVariant
                                          : KRowColors.disabledSubtitle(
                                              scheme,
                                              Theme.of(context).brightness,
                                              selected: selected,
                                            ),
                                    ),
                                    child: subtitle!,
                                  ),
                              ],
                            ),
                          ),
                          if (trailing != null) ...[
                            const KGap(KSpace.x3),
                            enabled
                                ? trailing!
                                : Opacity(opacity: .5, child: trailing!),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
