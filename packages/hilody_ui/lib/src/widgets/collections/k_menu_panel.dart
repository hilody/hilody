import 'package:material_ui/material_ui.dart';

import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_gap.dart';
import '../k_row_edges.dart';
import '../k_sheet_back_header.dart';
import '../setup/k_sheet_toast_host.dart';
import 'k_layered_menu_header.dart';
import 'k_menu_action_bar.dart';
import 'k_menu_row.dart';

/// Each mounted level owns exactly one scroll position, including while
/// another level covers it.
class KMenuPanel extends StatefulWidget {
  const KMenuPanel({
    super.key,
    required this.page,
    required this.backTooltip,
    required this.onBack,
    required this.onHeader,
    required this.onActivate,
    required this.onOpen,
    required this.onStay,
    this.onRunOver,
    required this.openRowId,
    required this.onAttachRowNode,
    required this.onDetachRowNode,
    this.onOpenRowMissing,
    required this.autofocus,
  });

  final KMenuPage page;
  final String? backTooltip;
  final VoidCallback? onBack;
  final VoidCallback? onHeader;
  final ValueChanged<VoidCallback> onActivate;
  final ValueChanged<VoidCallback> onStay;
  final ValueChanged<Future<bool> Function()>? onRunOver;
  final ValueChanged<KMenuRow> onOpen;
  final Object? openRowId;
  final void Function(Object, MenuRowFocusNode) onAttachRowNode;
  final void Function(Object, MenuRowFocusNode) onDetachRowNode;
  final VoidCallback? onOpenRowMissing;
  final bool autofocus;

  @override
  State<KMenuPanel> createState() => KMenuPanelState();
}

class KMenuPanelState extends State<KMenuPanel> {
  /// The rows: a load that fails says so over them, right above the bar.
  final _noticeKey = GlobalKey();

  final _scroll = ScrollController(keepScrollOffset: false);

  /// Moves the lazy list toward [rowId] when its tile has been recycled so the
  /// tile mounts and [Scrollable.ensureVisible] can align it precisely.
  Future<bool> scrollTowardRow(
    Object rowId, {
    required Duration duration,
    required Curve curve,
  }) async {
    if (!_scroll.hasClients) return false;
    final located = _locateItem(widget.page, rowId);
    if (located == null) return false;
    final (itemIndex, itemCount) = located;
    if (itemCount <= 0) return false;
    final p = _scroll.position;
    final perItem = (p.maxScrollExtent + p.viewportDimension) / itemCount;
    final target = (itemIndex * perItem - p.viewportDimension / 2).clamp(
      p.minScrollExtent,
      p.maxScrollExtent,
    );
    if ((target - p.pixels).abs() < 0.5) return false;
    if (duration == Duration.zero) {
      _scroll.jumpTo(target);
    } else {
      await _scroll.animateTo(target, duration: duration, curve: curve);
    }
    return true;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.page;
    assert(page.actions.isEmpty || page.footer.isEmpty);
    assert(
      menuRowIdsUnique(page),
      'Two menu rows share a sub-page and title: give them a KMenuRow.key.',
    );
    // The route adds a 24 dp gap on top of the system inset. Reclaim
    // vertical padding around long lists without shrinking tap targets.
    final compact =
        kHostIsSheet(context) &&
        !page.legacyBar &&
        page.actions.isNotEmpty &&
        page.groups.expand((g) => g).length >= 4 &&
        MediaQuery.textScalerOf(context).scale(16) <= 16;
    Widget body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.onBack != null)
          KSheetBackHeader(
            compact: true,
            title: page.title ?? '',
            backTooltip: widget.backTooltip,
            onBack: widget.onBack!,
          )
        else if (page.header != null)
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: KSpace.x4,
              vertical: compact ? KSpace.x1 : KSpace.x2,
            ),
            child: KMenuHeader(
              page: page,
              onTap: widget.onHeader,
              onActivate: widget.onActivate,
              onStay: widget.onStay,
              onRunOver: widget.onRunOver,
            ),
          ),
        Flexible(child: _body(page, compact)),
      ],
    );
    // A header button or a self-loading action says what went wrong while the
    // menu is still open, so the toast has to be drawn over it.
    if (page.header != null || page.actions.any((a) => a.onLoad != null)) {
      body = KSheetToastHost(
        overBottom: true,
        child: KeyedSubtree(key: _noticeKey, child: body),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(child: body),
        if (page.actions.isNotEmpty)
          KMenuActionBar(
            onToggle: widget.onStay,
            onOpen: widget.onOpen,
            openRowId: widget.openRowId,
            onAttachRowNode: widget.onAttachRowNode,
            onDetachRowNode: widget.onDetachRowNode,
            onRunOver: widget.onRunOver,
            onNotice: (message) =>
                KSheetToastHost.show(_noticeKey.currentContext!, message),
            actions: page.actions,
            onActivate: widget.onActivate,
          )
        else if (page.footer.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(KSpace.x4),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, button) in page.footer.indexed) ...[
                    if (i > 0) const KGap(KSpace.x3),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () => widget.onActivate(button.onPressed),
                        icon: Icon(button.icon),
                        label: Text(
                          button.label,
                          softWrap: true,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _body(KMenuPage page, bool compact) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final mobile = kHostIsSheet(context);
    final color = mobile
        ? scheme.surfaceContainerHigh
        : scheme.surfaceContainerLowest;
    final items = <Widget>[
      if (page.note != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(
            KSpace.x1,
            KSpace.x1,
            KSpace.x1,
            KSpace.x3,
          ),
          child: Text(
            page.note!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
    ];
    var first = widget.autofocus;
    var count = 0;
    final oneLine = compact && page.groups.expand((g) => g).length >= 5;
    var openRowFound = page.actions.any(
      (a) => a.opens != null && menuRowId(a.opens!) == widget.openRowId,
    );
    for (final card in _mergeCards(page.groups)) {
      if (count > 0) items.add(const KGap(KSpace.x2));
      final children = <Widget>[];
      for (final index in card) {
        final heading = page.groupTitles.elementAtOrNull(index);
        if (heading != null) {
          children.add(
            Padding(
              padding: const EdgeInsets.fromLTRB(
                KSpace.x4,
                KSpace.x2,
                KSpace.x4,
                KSpace.x1,
              ),
              child: Text(
                heading,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          );
        }
        for (final row in page.groups[index]) {
          count++;
          final rowId = menuRowId(row);
          final isOpen = rowId == widget.openRowId && row.opens != null;
          if (isOpen) openRowFound = true;
          children.add(
            KMenuRowTile(
              row: row,
              oneLine: oneLine,
              compact: compact,
              autofocus: first && row.active,
              open: !mobile && isOpen,
              onActivate: widget.onActivate,
              onOpen: () => widget.onOpen(row),
              onStay: widget.onStay,
              onRunOver: widget.onRunOver,
              onAttachNode: (node) => widget.onAttachRowNode(rowId, node),
              onDetachNode: (node) => widget.onDetachRowNode(rowId, node),
            ),
          );
          if (row.active) first = false;
        }
      }
      // Slice large cards at row boundaries so even a single group with
      // hundreds of entries is built lazily.
      if (children.length > _lazyFrom) {
        for (final (i, child) in children.indexed) {
          items.add(
            Material(
              color: color,
              borderRadius: BorderRadius.vertical(
                top: i == 0 ? KRadius.md.topLeft : Radius.zero,
                bottom: i == children.length - 1
                    ? KRadius.md.bottomLeft
                    : Radius.zero,
              ),
              clipBehavior: Clip.antiAlias,
              child: child,
            ),
          );
        }
      } else {
        items.add(
          Material(
            color: color,
            borderRadius: KRadius.md,
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        );
      }
    }
    if (widget.openRowId != null && !openRowFound) {
      widget.onOpenRowMissing?.call();
    }
    Widget list = ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: ListView.builder(
        controller: _scroll,
        shrinkWrap: count <= _lazyFrom,
        padding: EdgeInsets.symmetric(
          horizontal: KSpace.x3,
          vertical: compact ? 0 : KSpace.x1,
        ),
        itemCount: items.length,
        itemBuilder: (_, i) => items[i],
      ),
    );
    if (!mobile) {
      list = Scrollbar(
        controller: _scroll,
        thumbVisibility: true,
        thickness: 4,
        radius: const Radius.circular(2),
        child: list,
      );
    }
    return list;
  }

  static const _lazyFrom = 24;
}

/// Returns `(itemIndex, itemCount)` in the panel's `ListView` for [rowId],
/// matching the exact card-merging and lazy-slicing layout of `_body`.
(int, int)? _locateItem(KMenuPage page, Object rowId) {
  var itemCount = page.note == null ? 0 : 1;
  var seenRows = 0;
  int? found;
  for (final card in _mergeCards(page.groups)) {
    if (seenRows > 0) itemCount++;
    var cardChildren = 0;
    int? rowPosInCard;
    for (final index in card) {
      if (page.groupTitles.elementAtOrNull(index) != null) cardChildren++;
      for (final row in page.groups[index]) {
        if (found == null && rowPosInCard == null && menuRowId(row) == rowId) {
          rowPosInCard = cardChildren;
        }
        cardChildren++;
        seenRows++;
      }
    }
    if (cardChildren > KMenuPanelState._lazyFrom) {
      if (rowPosInCard != null) found = itemCount + rowPosInCard;
      itemCount += cardChildren;
    } else {
      if (rowPosInCard != null) found = itemCount;
      itemCount += 1;
    }
  }
  return found == null ? null : (found, itemCount);
}

/// Keep group indices so headings survive a merge and never count as rows.
List<List<int>> _mergeCards(List<List<KMenuRow>> groups) {
  final cards = <List<int>>[];
  var lastSize = 0;
  for (final (index, rows) in groups.indexed) {
    if (rows.isEmpty) continue;
    if (cards.isEmpty || (lastSize > 1 && rows.length > 1)) {
      cards.add([]);
      lastSize = 0;
    }
    cards.last.add(index);
    lastSize += rows.length;
  }
  return cards;
}
