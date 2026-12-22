import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../layout/form_factor.dart';
import '../tokens/k_font.dart';
import '../tokens/k_icon_size.dart';
import '../tokens/k_motion.dart';
import '../tokens/k_shape.dart';
import '../tokens/k_space.dart';
import 'k_anchored_panel.dart';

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

/// The one button under the rows of a [KSuggestionList].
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
/// rows, and at most one button under them.
///
/// It takes no focus (the field keeps it and handles the keys): the caller
/// says which row is [selected], and the list scrolls to keep it whole in
/// view. The rows are at most [maxVisibleRows] and a half tall, then scroll.
/// With less height than that the rows shrink first, then the button goes,
/// then the title.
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
    this.footerAction,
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
  final KSuggestionAction? footerAction;

  /// Whole rows before the list scrolls (half of the next one shows too);
  /// null is 4 on the mobile shell and 6 on the desktop one.
  final int? maxVisibleRows;

  @override
  State<KSuggestionList<T>> createState() => _KSuggestionListState<T>();
}

class _KSuggestionListState<T> extends State<KSuggestionList<T>> {
  final _scroll = ScrollController();
  final _selectedRow = GlobalKey();
  double? _viewport;

  @override
  void initState() {
    super.initState();
    _showSelected(animate: false);
  }

  @override
  void didUpdateWidget(KSuggestionList<T> old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected ||
        old.items.length != widget.items.length) {
      _showSelected(animate: true);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Scrolls just enough to have the selected row whole in view.
  void _showSelected({required bool animate}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _selectedRow.currentContext?.findRenderObject();
      if (!mounted || row == null || !_scroll.hasClients) return;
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
    });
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
    final footer = widget.footerAction;

    Widget list = SingleChildScrollView(
      controller: _scroll,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, item) in widget.items.indexed)
            _Row(
              key: i == widget.selected ? _selectedRow : null,
              item: item,
              selected: i == widget.selected,
              extent: rowExtent,
              onTap: item.enabled ? () => widget.onChoose(item.value) : null,
            ),
          if (widget.items.isEmpty && widget.emptyText != null)
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: rowExtent),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: KSpace.x4),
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
        _showSelected(animate: false);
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
          child: _SuggestionColumn(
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
                  spacing: KSpace.x3,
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
                        style: text.labelSmall?.copyWith(color: muted),
                      ),
                  ],
                ),
              ),
              list,
              if (footer == null)
                const SizedBox.shrink()
              else
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Divider(height: 1, color: scheme.outlineVariant),
                    _Tappable(
                      extent: rowExtent,
                      onTap: footer.onTap,
                      label: footer.label,
                      child: Row(
                        children: [
                          Icon(
                            footer.icon,
                            size: KIconSize.sm,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: KSpace.x2),
                          Expanded(
                            child: Text(
                              footer.label,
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

/// The tap area and tint of a row or of the button: rounded and inset on the
/// desktop shell, full width and square on the mobile one.
class _Tappable extends StatelessWidget {
  const _Tappable({
    required this.extent,
    required this.onTap,
    required this.label,
    required this.child,
    this.selected,
  });

  final double extent;

  /// Null: disabled.
  final VoidCallback? onTap;
  final String label;
  final bool? selected;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    // 36 of a 40 dp desktop row is tinted.
    final gap = desktop ? KSpace.x1 / 2 : 0.0;
    final radius = desktop ? KRadius.xs : BorderRadius.zero;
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
            hoverColor: scheme.onSurface.withValues(alpha: 0.08),
            highlightColor: scheme.onSurface.withValues(alpha: 0.12),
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
            : text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
    );
    final second = subtitle == null
        ? null
        : Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          );
    final Widget content;
    if (icon == null) {
      content = Row(
        children: [
          // The title keeps its width while the line has room for it.
          Flexible(flex: 0, child: title),
          if (second != null) ...[
            const SizedBox(width: KSpace.x3),
            Expanded(child: second),
          ],
        ],
      );
    } else {
      final tile = desktop ? 28.0 : 32.0;
      content = Padding(
        padding: const EdgeInsets.symmetric(vertical: KSpace.x1 / 2),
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

/// Title, rows and button, in that order. The rows take what the other two
/// leave; when that is less than one row the button goes, then the title.
class _SuggestionColumn extends MultiChildRenderObjectWidget {
  const _SuggestionColumn({
    required this.rowExtent,
    required this.maxRowsExtent,
    required super.children,
  });

  final double rowExtent;
  final double maxRowsExtent;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSuggestionColumn(rowExtent, maxRowsExtent);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSuggestionColumn renderObject,
  ) => renderObject.update(rowExtent, maxRowsExtent);
}

class _ColumnParentData extends ContainerBoxParentData<RenderBox> {
  bool shown = true;
}

class _RenderSuggestionColumn extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _ColumnParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _ColumnParentData> {
  _RenderSuggestionColumn(this._rowExtent, this._maxRowsExtent);

  double _rowExtent;
  double _maxRowsExtent;

  void update(double rowExtent, double maxRowsExtent) {
    if (rowExtent == _rowExtent && maxRowsExtent == _maxRowsExtent) return;
    _rowExtent = rowExtent;
    _maxRowsExtent = maxRowsExtent;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _ColumnParentData) {
      child.parentData = _ColumnParentData();
    }
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final title = firstChild!;
    final rows = childAfter(title)!;
    final footer = lastChild!;
    final loose = BoxConstraints.tightFor(width: width);
    title.layout(loose, parentUsesSize: true);
    footer.layout(loose, parentUsesSize: true);
    final room = constraints.maxHeight;
    final withFooter =
        title.size.height + footer.size.height + _rowExtent <= room;
    final withTitle = withFooter || title.size.height + _rowExtent <= room;
    final titleHeight = withTitle ? title.size.height : 0.0;
    final footerHeight = withFooter ? footer.size.height : 0.0;
    rows.layout(
      BoxConstraints(
        minWidth: width,
        maxWidth: width,
        maxHeight: math.max(
          0,
          math.min(_maxRowsExtent, room - titleHeight - footerHeight),
        ),
      ),
      parentUsesSize: true,
    );
    var y = 0.0;
    for (final (child, shown) in [
      (title, withTitle),
      (rows, true),
      (footer, withFooter),
    ]) {
      final data = child.parentData! as _ColumnParentData
        ..shown = shown
        ..offset = Offset(0, y);
      if (data.shown) y += child.size.height;
    }
    size = constraints.constrain(Size(width, y));
  }

  Iterable<RenderBox> get _shown sync* {
    for (var c = firstChild; c != null; c = childAfter(c)) {
      if ((c.parentData! as _ColumnParentData).shown) yield c;
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final c in _shown) {
      context.paintChild(
        c,
        offset + (c.parentData! as _ColumnParentData).offset,
      );
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final c in _shown) {
      final hit = result.addWithPaintOffset(
        offset: (c.parentData! as _ColumnParentData).offset,
        position: position,
        hitTest: (result, local) => c.hitTest(result, position: local),
      );
      if (hit) return true;
    }
    return false;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) =>
      _shown.forEach(visitor);
}
