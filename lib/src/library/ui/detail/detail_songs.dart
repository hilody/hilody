import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/play_context.dart';
import '../../domain/browse/list_sort.dart';
import '../../domain/browse/song_scope.dart';
import '../../state/browse/list_prefs_providers.dart';
import '../../state/browse/song_list_providers.dart';
import '../browse/library_fast_scroll.dart';
import '../browse/library_labels.dart';
import '../browse/library_list_scaffold.dart';
import '../browse/list_filter.dart';
import '../browse/list_sort_dialog.dart';
import '../browse/list_sort_popover.dart';
import '../browse/page_layer_scope.dart';
import 'detail_songs_count.dart';
import 'filter_field_focus.dart';
import '../selection/selection_inset.dart';
import '../songs/song_fast_scroll_feed.dart';
import '../songs/song_list.dart';

/// The songs part of a detail page: a sticky list bar (`N songs · length`,
/// sort chip, filter toggle), the filter field and the rows, as slivers for
/// the page's own scroll view. Owns the filter of the page, which is never
/// stored; Back and Esc close the field first (`PageLayerScope`).
///
/// The page's scroll view gets the fast scroller: the host owns its
/// controller and target and hands the config to [builder]; the page puts it on
/// its scroll view (`KDetailLayout.fastScroll`, or `controller:` + `wrap`). The
/// sticky bar's height is the target's pinned extent, so a jump puts a row right
/// under the bar. Groups and type-ahead follow the page's scope, sort and
/// filter; an album sorted by track number has `Disc N` groups only with two
/// discs or more.
///
/// The sort is remembered per [list] (`albumTracks` or `detailSongs`).
/// [durationMs] is the length of the whole scope, shown while no filter is
/// typed.
class DetailSongsHost extends ConsumerStatefulWidget {
  const DetailSongsHost({
    super.key,
    required this.list,
    required this.item,
    required this.scope,
    required this.playContext,
    required this.builder,
    this.hasSongs = true,
    this.durationMs,
    this.showNumber = false,
    this.showAlbum = true,
    this.numberMax,
  });

  final BrowseList list;

  /// Id of the page's item: its sort is remembered for the session.
  final String item;
  final SongScope scope;

  /// False leaves the songs part out (an artist with no song of its own). The
  /// host stays in the tree either way, so the filter and scroll of the page
  /// survive the first song arriving.
  final bool hasSongs;
  final PlayContext playContext;
  final int? durationMs;
  final bool showNumber;
  final bool showAlbum;

  /// The largest track number of the list (see `SongSlivers.numberMax`).
  final int? numberMax;

  /// Builds the page around the song [slivers] and its [fastScroll].
  final Widget Function(
    BuildContext context,
    List<Widget> slivers,
    KFastScrollerConfig fastScroll,
  )
  builder;

  @override
  ConsumerState<DetailSongsHost> createState() => _DetailSongsHostState();
}

class _DetailSongsHostState extends ConsumerState<DetailSongsHost> {
  final ListFilter _filter = ListFilter();
  final FocusNode _focus = FocusNode(
    debugLabel: 'DetailSongsHost',
    skipTraversal: true,
  );
  final ListSortGuard _sortGuard = ListSortGuard();
  final LibraryFastScrollModel _fast = LibraryFastScrollModel(1);
  final SongFastScrollFeed _feed = SongFastScrollFeed();

  /// Wraps the filter field, to reach the field's own focus node.
  final FocusNode _fieldScope = FocusNode(
    debugLabel: 'DetailSongsHost.filterField',
    canRequestFocus: false,
    skipTraversal: true,
  );

  @override
  void initState() {
    super.initState();
    _filter.addListener(_onFilterChanged);
  }

  @override
  void dispose() {
    _sortGuard.close();
    _filter
      ..removeListener(_onFilterChanged)
      ..dispose();
    _focus.dispose();
    _fieldScope.dispose();
    _fast.dispose();
    super.dispose();
  }

  void _onFilterChanged() {
    if (mounted) setState(() {});
  }

  void _toggleFilter() {
    _filter.toggle();
    if (!_filter.open) return;
    focusFilterField(_fieldScope, stillOpen: () => mounted && _filter.open);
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
    final page = (list: widget.list, item: widget.item);
    return openListSort(
      context,
      list: widget.list,
      anchor: anchor,
      guard: _sortGuard,
      read: () => container.read(detailSortProvider(page)),
      write: (sort) =>
          container.read(detailSortOverridesProvider.notifier).set(page, sort),
      reset: () async =>
          container.read(detailSortOverridesProvider.notifier).clear(page),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final gutter = libraryBarGutter(context);
    final page = (list: widget.list, item: widget.item);
    final sort = ref.watch(detailSortProvider(page));
    // The songs went away: the filter has nothing to narrow and goes too.
    _filter.closeWhenEmpty(empty: !widget.hasSongs, alive: () => mounted);
    final barHeight = KListSortFilterBar.heightFor(
      MediaQuery.textScalerOf(context),
    );
    SongListKey key() =>
        (scope: widget.scope, sort: sort, filter: _filter.text);
    _feed.read(ref, key());
    final target = _fast.targets.single..pinnedExtent = barHeight;
    final fastScroll = _fast.config(
      context,
      ref,
      sections: [withoutLoneDisc(_feed.sections, sort.primary.criterion)],
      sort: sort.primary.criterion,
      total: _feed.songs,
      unit: LibraryUnit.songs,
      songs: true,
      enabled: widget.hasSongs,
      onTypeAhead: (prefix) => _feed.typeAhead(
        ref,
        mounted: () => mounted,
        key: key(),
        // Read at call time: a sort or filter change after the tap must trip
        // the stale-key guard.
        current: () => (
          scope: widget.scope,
          sort: ref.read(detailSortProvider(page)),
          filter: _filter.text,
        ),
        prefix: prefix,
      ),
    );
    final slivers = <Widget>[
      if (widget.hasSongs) ...[
        KStickyBarSliver(
          // shortcut: fast scroll still counts one line; off by one row when
          // the bar wraps. Measure the bar if that shows.
          grow: isBigText(MediaQuery.textScalerOf(context)),
          height: barHeight,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            child: KListSortFilterBar(
              leading: DetailSongsCount(
                scope: widget.scope,
                sort: sort,
                filter: _filter.text,
                durationMs: widget.durationMs,
              ),
              sortLabel: sortOrderLabel(l10n, sort),
              ascending: !sort.primary.descending,
              onSortPressed: _openSort,
              // The order at press time, not this build's: two taps in one frame
              // must flip twice.
              onReverse: () => unawaited(
                ref
                    .read(detailSortOverridesProvider.notifier)
                    .set(page, ref.read(detailSortProvider(page)).reversed()),
              ),
              reverseTooltip: l10n.libraryOrderReverse,
              filterOpen: _filter.open,
              onFilterToggle: _toggleFilter,
              sortTooltip: l10n.libraryOrderTooltip,
              filterTooltip: l10n.libraryFilter,
            ),
          ),
        ),
        if (_filter.open)
          SliverToBoxAdapter(
            child: Focus(
              focusNode: _fieldScope,
              child: Padding(
                padding: EdgeInsets.fromLTRB(gutter, 0, gutter, KSpace.x2),
                child: KFilterField(
                  controller: _filter.controller,
                  hint: l10n.libraryFilterSongsHint,
                  closeTooltip: l10n.libraryFilterClose,
                  onChanged: (text) => _filter.typed(text, () => mounted),
                  onClose: _filter.close,
                ),
              ),
            ),
          ),
        SongSlivers(
          scope: widget.scope,
          sort: sort,
          filter: _filter.text,
          playContext: widget.playContext,
          showNumber: widget.showNumber,
          showAlbum: widget.showAlbum,
          numberMax: widget.numberMax,
          fastScroll: target,
          onWindow: (w) => _feed.window = w,
        ),
      ],
      const SelectionInsetSliver(),
    ];
    return PageLayerScope(
      active: _filter.open && widget.hasSongs,
      closeTop: _closeFilter,
      focusNode: _focus,
      child: widget.builder(context, slivers, fastScroll),
    );
  }
}
