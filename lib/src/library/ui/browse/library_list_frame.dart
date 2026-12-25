import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/browse/list_sort.dart';
import '../../domain/browse/sort_order.dart';
import '../../domain/browse/list_view_prefs.dart';
import '../../state/browse/list_prefs_providers.dart';
import 'library_labels.dart';
import 'library_list_scaffold.dart';
import 'list_filter.dart';
import 'list_sort_dialog.dart';
import 'list_sort_popover.dart';
import 'page_layer_scope.dart';

/// What a list page shows right now: remembered sort and layout, the text
/// typed in the filter field (empty when it is closed) and whether the field
/// is open (a page with a Back rule of its own yields while it is).
typedef LibraryListInput = ({
  SortOrder sort,
  CollectionView view,
  String filter,
  bool filterOpen,
});

/// The two halves a page puts into [LibraryListFrame]: the left group of the
/// bar (counts, play buttons, breadcrumb) and the list.
typedef LibraryListContent = ({Widget leading, Widget body});

/// Bar above a list (sort chip, filter toggle), the filter field under it and
/// the page [builder]'s list below. Owns the filter state of the page, which
/// is never persisted: closing the field clears it.
///
/// Back and Esc first close the filter field (a sort popover is its own route
/// and closes before that); see `PageLayerScope`.
class LibraryListFrame extends ConsumerStatefulWidget {
  const LibraryListFrame({
    super.key,
    required this.list,
    required this.filterHint,
    required this.builder,
    this.viewBuilder,
    this.headerBuilder,
    this.filterScope,
    this.keepFilter = false,
  });

  final BrowseList list;
  final String filterHint;
  final LibraryListContent Function(
    BuildContext context,
    LibraryListInput input,
  )
  builder;

  /// The grid / list switch for the bar, between the sort chip and the filter
  /// toggle; null = the list has one layout.
  final Widget? Function(BuildContext context, LibraryListInput input)?
  viewBuilder;

  /// A row above the bar (the folder header of the mobile Folders tab); null
  /// or a null result = none.
  final Widget? Function(BuildContext context, LibraryListInput input)?
  headerBuilder;

  /// When [filterScope] changes the filter text clears and the field stays as
  /// it was, unless [keepFilter].
  final Object? filterScope;
  final bool keepFilter;

  @override
  ConsumerState<LibraryListFrame> createState() => _LibraryListFrameState();
}

class _LibraryListFrameState extends ConsumerState<LibraryListFrame> {
  final ListFilter _filter = ListFilter();
  final FocusNode _focus = FocusNode(
    debugLabel: 'LibraryListFrame',
    skipTraversal: true,
  );
  final ListSortGuard _sortGuard = ListSortGuard();

  /// Wraps the filter field, to reach the field's own focus node.
  final FocusNode _fieldScope = FocusNode(
    debugLabel: 'LibraryListFrame.filterField',
    canRequestFocus: false,
    skipTraversal: true,
  );

  @override
  void initState() {
    super.initState();
    _filter.addListener(_onFilterChanged);
  }

  @override
  void didUpdateWidget(covariant LibraryListFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.filterScope != oldWidget.filterScope &&
        !widget.keepFilter &&
        (_filter.text.isNotEmpty || _filter.controller.text.isNotEmpty)) {
      _filter.restore((open: _filter.open, text: ''));
    }
  }

  @override
  void dispose() {
    _sortGuard.close();
    _filter
      ..removeListener(_onFilterChanged)
      ..dispose();
    _focus.dispose();
    _fieldScope.dispose();
    super.dispose();
  }

  void _onFilterChanged() {
    if (mounted) setState(() {});
  }

  /// The toggle button. The field's own autofocus yields while another widget
  /// holds focus, and the page (or the button just clicked) does. Without this
  /// the typing right after opening goes to the list's type-to-jump instead of
  /// the filter.
  void _toggleFilter() {
    _filter.toggle();
    if (!_filter.open) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_filter.open) return;
      _fieldScope.traversalDescendants
          .where(
            (n) =>
                n.canRequestFocus &&
                // reuse-ok: text-input-focus: finds the field to focus
                n.context?.findAncestorWidgetOfExactType<EditableText>() !=
                    null,
          )
          .firstOrNull
          ?.requestFocus();
    });
  }

  /// Back and Esc: closes the open field (true), else nothing to close.
  bool _closeFilter() {
    if (!_filter.open) return false;
    _filter.close();
    return true;
  }

  /// The container is taken now: the sort box is on the root navigator and
  /// can outlive this page, whose `ref` is dead by then.
  Future<void> _openSort(GlobalKey anchor) {
    final container = ProviderScope.containerOf(context);
    final list = widget.list;
    Future<void> write(SortOrder sort) =>
        container.read(libraryListViewsProvider.notifier).setSort(list, sort);
    return openListSort(
      context,
      list: list,
      anchor: anchor,
      guard: _sortGuard,
      read: () => container.read(libraryListViewsProvider).of(list).sort,
      write: write,
      reset: () => write(defaultSortOf(list)),
    );
  }

  void _reverseSort() {
    final list = widget.list;
    final current = ref.read(libraryListViewsProvider).of(list).sort;
    unawaited(
      ref
          .read(libraryListViewsProvider.notifier)
          .setSort(list, current.reversed()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final gutter = libraryBarGutter(context);
    final prefs = ref.watch(
      libraryListViewsProvider.select((v) => v.of(widget.list)),
    );
    final input = (
      sort: prefs.sort,
      view: prefs.view,
      filter: _filter.text,
      filterOpen: _filter.open,
    );
    final content = widget.builder(context, input);
    final header = widget.headerBuilder?.call(context, input);
    return PageLayerScope(
      active: _filter.open,
      closeTop: _closeFilter,
      focusNode: _focus,
      child: Column(
        children: [
          ?header,
          Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            child: KListSortFilterBar(
              leading: content.leading,
              view: widget.viewBuilder?.call(context, input),
              sortLabel: sortOrderLabel(l10n, prefs.sort),
              ascending: !prefs.sort.primary.descending,
              onSortPressed: _openSort,
              onReverse: _reverseSort,
              reverseTooltip: l10n.libraryOrderReverse,
              filterOpen: _filter.open,
              onFilterToggle: _toggleFilter,
              sortTooltip: l10n.libraryOrderTooltip,
              filterTooltip: l10n.libraryFilter,
            ),
          ),
          if (_filter.open)
            Padding(
              padding: EdgeInsets.fromLTRB(gutter, 0, gutter, KSpace.x2),
              child: Focus(
                focusNode: _fieldScope,
                canRequestFocus: false,
                skipTraversal: true,
                child: KFilterField(
                  controller: _filter.controller,
                  hint: widget.filterHint,
                  closeTooltip: l10n.libraryFilterClose,
                  onChanged: (text) => _filter.typed(text, () => mounted),
                  onClose: _filter.close,
                ),
              ),
            ),
          Expanded(child: KScrollInkSurface(child: content.body)),
        ],
      ),
    );
  }
}
