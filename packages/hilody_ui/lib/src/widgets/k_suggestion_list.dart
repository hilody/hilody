import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../layout/form_factor.dart';
import '../theme/k_row_colors.dart';
import '../tokens/k_font.dart';
import '../tokens/k_icon_size.dart';
import '../tokens/k_motion.dart';
import '../tokens/k_shape.dart';
import '../tokens/k_space.dart';
import 'k_anchored_panel.dart';
import 'k_suggestion_column.dart';

/// One row of a [KSuggestionList].
class KSuggestion<T> {
  const KSuggestion({
    required this.value,
    required this.title,
    this.subtitle,
    this.icon,
    this.code = false,
    this.enabled = true,
  });

  final T value;
  final String title;
  final String? subtitle;

  /// Shown in a tile at the start; the row then has two lines. Without it the
  /// title and subtitle share one line.
  final IconData? icon;

  /// The title is something typed as it is (`{{title}}`): mono, `primary`.
  final bool code;

  /// A row that cannot be chosen is dimmed; [subtitle] stays readable to say
  /// why.
  final bool enabled;
}

/// A button under the rows of a [KSuggestionList].
class KSuggestionAction {
  const KSuggestionAction({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
}

/// The list that floats above a text field while the user types: a title,
/// rows, and buttons under them.
///
/// It takes no focus (the field keeps it and handles the keys): the caller
/// says which row is [selected], and the list scrolls to keep it whole in
/// view. The rows are at most [maxVisibleRows] and a half tall, then scroll.
/// With less height than that the rows shrink first, then the buttons go
/// together, then the title.
class KSuggestionList<T> extends StatefulWidget {
  const KSuggestionList({
    super.key,
    required this.semanticLabel,
    required this.title,
    required this.items,
    required this.onChoose,
    this.selected,
    this.keyHint,
    this.emptyText,
    this.footerActions = const [],
    this.maxVisibleRows,
  });

  /// Spoken name of the whole list.
  final String semanticLabel;
  final String title;
  final List<KSuggestion<T>> items;
  final ValueChanged<T> onChoose;

  /// Index of the row Enter would use; null tints none.
  final int? selected;

  /// Keys of a keyboard, at the end of the title line; desktop shell only.
  final String? keyHint;

  /// The row shown when [items] is empty; it cannot be chosen.
  final String? emptyText;

  /// Buttons under the rows, top to bottom.
  final List<KSuggestionAction> footerActions;

  /// Whole rows before the list scrolls (half of the next one shows too);
  /// null is 4 on the mobile shell and 6 on the desktop one.
  final int? maxVisibleRows;

  @override
  State<KSuggestionList<T>> createState() => _KSuggestionListState<T>();
}

class _KSuggestionListState<T> extends State<KSuggestionList<T>> {
  final _scroll = ScrollController();
  final _selectedRow = GlobalKey();
  final _rowHeight = KRowHeight();
  double? _viewport;

  @override
  void didUpdateWidget(KSuggestionList<T> old) {
    super.didUpdateWidget(old);
    final sameValues = listEquals(
      [for (final item in old.items) item.value],
      [for (final item in widget.items) item.value],
    );
    if (old.selected != widget.selected || !sameValues) {
      _showSelected(animate: true);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Scrolls just enough to have the selected row whole in view; with none
  /// selected, back to the top.
  void _showSelected({required bool animate}) {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        // Stops a scroll that is still running towards an older row.
        _scroll.jumpTo(_scroll.offset);
        if (widget.selected == null) return _scroll.jumpTo(0);
        final row = _selectedRow.currentContext?.findRenderObject();
        if (row == null) return;
        final duration = !animate || MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : KMotion.fast;
        // Each does nothing for a row on the other side of the box.
        for (final policy in const [
          ScrollPositionAlignmentPolicy.keepVisibleAtStart,
          ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ]) {
          _scroll.position.ensureVisible(
            row,
            duration: duration,
            alignmentPolicy: policy,
          );
        }
      })
      // The metrics notification comes after its frame: ask for the next one.
      ..ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = theme.textTheme;
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final rowExtent = desktop ? 40.0 : 48.0;
    final rows = widget.maxVisibleRows ?? (desktop ? 6 : 4);
    final muted = scheme.onSurfaceVariant;
    final hint = desktop ? widget.keyHint : null;
    final actions = widget.footerActions;

    Widget list = SingleChildScrollView(
      controller: _scroll,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, item) in widget.items.indexed)
            KRowProbe(
              height: i == (widget.selected ?? 0) ? _rowHeight : null,
              child: _Row(
                key: i == widget.selected ? _selectedRow : null,
                item: item,
                selected: i == widget.selected,
                extent: rowExtent,
                onTap: item.enabled ? () => widget.onChoose(item.value) : null,
              ),
            ),
          // Measured without a text too, or the last row's height would stay.
          if (widget.items.isEmpty)
            KRowProbe(
              height: _rowHeight,
              child: widget.emptyText == null
                  ? const SizedBox.shrink()
                  : ConstrainedBox(
                      constraints: BoxConstraints(minHeight: rowExtent),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: KSpace.x4,
                        ),
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          heightFactor: 1,
                          child: Text(
                            widget.emptyText!,
                            style: text.bodyMedium?.copyWith(color: muted),
                          ),
                        ),
                      ),
                    ),
            ),
        ],
      ),
    );
    // Only the desktop shell draws a scrollbar, a thin one.
    list = ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: list,
    );
    if (desktop) {
      list = Scrollbar(controller: _scroll, thickness: 4, child: list);
    }
    // A row that gets cut off (the keyboard opened) is scrolled back to.
    list = NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) {
        // Also sent for a plain scroll: only a new height matters here, or
        // the jump would cut the scroll animation short.
        if (n.metrics.viewportDimension == _viewport) return false;
        _viewport = n.metrics.viewportDimension;
        if (widget.selected != null) _showSelected(animate: false);
        return false;
      },
      child: list,
    );

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: widget.semanticLabel,
      child: kAnchoredPanelMaterial(
        context,
        Padding(
          padding: const EdgeInsets.symmetric(vertical: KSpace.x2),
          child: KSuggestionColumn(
            rowHeight: _rowHeight,
            rowExtent: rowExtent,
            maxRowsExtent: (rows + 0.5) * rowExtent,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: KSpace.x4,
                  vertical: KSpace.x1,
                ),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: KSpace.x2,
                  children: [
                    Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.labelMedium?.copyWith(color: muted),
                    ),
                    if (hint != null)
                      Text(
                        hint,
                        style: text.labelMedium?.copyWith(
                          color: muted,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                  ],
                ),
              ),
              list,
              if (actions.isEmpty)
                const SizedBox.shrink()
              else
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Divider(
                      height: 2 * KSpace.x1 + 1,
                      thickness: 1,
                      color: scheme.outlineVariant,
                    ),
                    for (final action in actions)
                      _Tappable(
                        extent: rowExtent,
                        onTap: action.onTap,
                        stateColor: scheme.primary,
                        label: action.label,
                        child: Row(
                          children: [
                            Icon(
                              action.icon,
                              size: KIconSize.sm,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: KSpace.x2),
                            Expanded(
                              child: Text(
                                action.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text.labelLarge?.copyWith(
                                  color: scheme.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The tap area and tint of a row or of a button: rounded and inset on the
/// desktop shell, full width and square on the mobile one.
class _Tappable extends StatelessWidget {
  const _Tappable({
    required this.extent,
    required this.onTap,
    required this.label,
    required this.child,
    this.selected,
    this.stateColor,
  });

  final double extent;

  /// Null: disabled.
  final VoidCallback? onTap;
  final String label;
  final bool? selected;
  final Widget child;

  /// Colour of the hover and press layers; null is `onSurface`.
  final Color? stateColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    // 36 of a 40 dp desktop row is tinted.
    final gap = desktop ? KSpace.x1 / 2 : 0.0;
    final radius = desktop ? KRadius.xs : BorderRadius.zero;
    final layer = stateColor ?? scheme.onSurface;
    return Semantics(
      button: true,
      enabled: onTap != null,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: desktop ? KSpace.x2 : 0,
          vertical: gap,
        ),
        child: Material(
          color: selected ?? false
              ? scheme.secondaryContainer
              : Colors.transparent,
          borderRadius: radius,
          child: InkWell(
            onTap: onTap,
            // Taking focus would pull the cursor out of the field.
            canRequestFocus: false,
            borderRadius: radius,
            hoverColor: KRowColors.hover(layer),
            highlightColor: KRowColors.menuPress(layer),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: extent - 2 * gap),
              child: Padding(
                // The text is 16 from the panel edge on both shells.
                padding: EdgeInsets.symmetric(
                  horizontal: desktop ? KSpace.x2 : KSpace.x4,
                ),
                child: Align(heightFactor: 1, child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Row<T> extends StatelessWidget {
  const _Row({
    super.key,
    required this.item,
    required this.selected,
    required this.extent,
    required this.onTap,
  });

  final KSuggestion<T> item;
  final bool selected;
  final double extent;
  final VoidCallback? onTap;

  static const double _dimmed = 0.45;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    Widget dim(Widget child) =>
        item.enabled ? child : Opacity(opacity: _dimmed, child: child);
    final icon = item.icon;
    final subtitle = item.subtitle;
    final onTint = selected ? scheme.onSecondaryContainer : null;
    final title = dim(
      Text(
        item.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: item.code
            ? text.bodyMedium?.copyWith(
                fontFamily: KFont.mono,
                fontFamilyFallback: KFont.monoFallback,
                color: scheme.primary,
              )
            : text.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: onTint,
              ),
      ),
    );
    final second = subtitle == null
        ? null
        : Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.bodySmall?.copyWith(
              color: onTint ?? scheme.onSurfaceVariant,
            ),
          );
    final Widget content;
    if (icon == null) {
      // The title keeps its width while the line has room for it, and is cut
      // at the width of the row.
      content = LayoutBuilder(
        builder: (context, line) => Row(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: line.maxWidth),
              child: title,
            ),
            // The gap is inside, so it gives way with the description.
            if (second != null)
              Expanded(
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: KSpace.x3),
                  child: second,
                ),
              ),
          ],
        ),
      );
    } else {
      final tile = desktop ? 28.0 : 32.0;
      content = Padding(
        // A desktop row is 40: two lines of text and no more.
        padding: EdgeInsets.symmetric(vertical: desktop ? 0 : KSpace.x1 / 2),
        child: Row(
          children: [
            dim(
              Container(
                width: tile,
                height: tile,
                decoration: BoxDecoration(
                  color: scheme.tertiaryContainer,
                  borderRadius: KRadius.xs,
                ),
                child: Icon(
                  icon,
                  size: desktop ? 18 : KIconSize.sm,
                  color: scheme.onTertiaryContainer,
                ),
              ),
            ),
            const SizedBox(width: KSpace.x3),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [title, ?second],
              ),
            ),
          ],
        ),
      );
    }
    return _Tappable(
      extent: extent,
      onTap: onTap,
      selected: selected,
      label: [item.title, ?subtitle].join(', '),
      child: content,
    );
  }
}
