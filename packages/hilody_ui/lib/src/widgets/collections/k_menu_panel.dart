import 'package:material_ui/material_ui.dart';

import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_gap.dart';
import '../k_row_edges.dart';
import '../k_sheet_back_header.dart';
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
    required this.openRowIndex,
    required this.onAttachRowNode,
    required this.onDetachRowNode,
    required this.autofocus,
  });

  final KMenuPage page;
  final String? backTooltip;
  final VoidCallback? onBack;
  final VoidCallback? onHeader;
  final ValueChanged<VoidCallback> onActivate;
  final ValueChanged<VoidCallback> onStay;
  final void Function(KMenuRow, int) onOpen;
  final int? openRowIndex;
  final void Function(int, MenuRowFocusNode) onAttachRowNode;
  final void Function(int, MenuRowFocusNode) onDetachRowNode;
  final bool autofocus;

  @override
  State<KMenuPanel> createState() => _KMenuPanelState();
}

class _KMenuPanelState extends State<KMenuPanel> {
  final _scroll = ScrollController(keepScrollOffset: false);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.page;
    assert(page.actions.isEmpty || page.footer.isEmpty);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.onBack != null)
          KSheetBackHeader(
            title: page.title ?? '',
            backTooltip: widget.backTooltip,
            onBack: widget.onBack!,
          )
        else if (page.header != null)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: KSpace.x4,
              vertical: KSpace.x2,
            ),
            child: KMenuHeader(page: page, onTap: widget.onHeader),
          ),
        Flexible(child: _body(page)),
        if (page.actions.isNotEmpty)
          KMenuActionBar(
            onToggle: widget.onStay,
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

  Widget _body(KMenuPage page) {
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
          final rowIndex = count++;
          children.add(
            KMenuRowTile(
              row: row,
              autofocus: first && row.active,
              open: !mobile && rowIndex == widget.openRowIndex,
              onActivate: widget.onActivate,
              onOpen: () => widget.onOpen(row, rowIndex),
              onStay: widget.onStay,
              onAttachNode: (node) => widget.onAttachRowNode(rowIndex, node),
              onDetachNode: (node) => widget.onDetachRowNode(rowIndex, node),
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
    return ListView.builder(
      controller: _scroll,
      shrinkWrap: count <= _lazyFrom,
      padding: const EdgeInsets.symmetric(
        horizontal: KSpace.x3,
        vertical: KSpace.x1,
      ),
      itemCount: items.length,
      itemBuilder: (_, i) => items[i],
    );
  }

  static const _lazyFrom = 24;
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
