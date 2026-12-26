import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../domain/playlists/playlist_models.dart';
import '../../../domain/playlists/playlist_sort.dart';
import '../../../state/playlists/playlist_prefs_providers.dart';
import '../../browse/fast_scroll_wiring.dart';
import '../../browse/library_fast_scroll.dart';
import '../../browse/library_labels.dart';
import '../../browse/library_list_scaffold.dart';
import '../../browse/offline_note.dart';
import '../../detail/filter_field_focus.dart';
import '../../browse/page_ticker_listener.dart';
import '../../browse/list_sort_dialog.dart';
import '../../selection/selection_inset.dart';
import '../menu/playlist_menu_rows.dart';
import 'playlist_edit_host.dart';
import 'playlist_entry_removal.dart';
import 'playlist_edit_mode.dart';
import 'playlist_filter_field_sliver.dart';
import '../../browse/list_filter.dart';
import 'playlist_list_bar.dart';
import 'playlist_missing_note.dart';
import 'playlist_page_actions.dart';
import 'playlist_page_states.dart';
import 'playlist_play_gate.dart';
import 'playlist_row_actions.dart';
import 'playlist_rows_sliver.dart';
import '../../selection/select_all_claim.dart';
import 'playlist_shown_entries.dart';
import 'playlist_sort_actions.dart';
import 'playlist_type_ahead.dart';

/// The songs part of a playlist page: the sticky list bar, the filter field,
/// the missing-songs note and the rows, as slivers for the page's own scroll
/// view; or the empty state. Owns what is never stored: the filter, and the
/// sort box (closed with the page). The filter state itself is the page's
/// (its Back / Esc chain reads it).
///
/// The sort is remembered per playlist (`playlistTrackSortsProvider`). In
/// [edit] mode the page shows the playlist's own order with no filter, whatever
/// is stored; leaving it brings the stored sort and the filter back as they
/// were. The fast scroller covers the rows: groups come from the shown rows
/// (worked out with them, once), the playlist's own order has none, and edit
/// mode switches it off so the drag handles keep the edge. While a row is
/// dragged the rows are frozen (`ReorderFreeze`).
class PlaylistSongsHost extends ConsumerStatefulWidget {
  const PlaylistSongsHost({
    super.key,
    required this.detail,
    required this.edit,
    required this.filter,
    required this.pageFocus,
    required this.builder,
  });

  final PlaylistDetail detail;
  final PlaylistEditMode edit;
  final ListFilter filter;

  /// The page's focus node: where focus lands when the last row is removed.
  final FocusNode pageFocus;

  /// Builds the page around the song [slivers]. [serving] and [play] are the
  /// Play / shuffle gate, kept here because this host outlives the layout
  /// switch between the wide and the narrow page.
  final Widget Function(
    BuildContext context,
    List<Widget> slivers,
    bool serving,
    void Function({required bool shuffle}) play,
    KFastScrollerConfig fastScroll,
  )
  builder;

  @override
  ConsumerState<PlaylistSongsHost> createState() => _PlaylistSongsHostState();
}

class _PlaylistSongsHostState extends ConsumerState<PlaylistSongsHost>
    with PageTickerListener<PlaylistSongsHost> {
  ListFilter get _filter => widget.filter;
  final ListSortGuard _sortGuard = ListSortGuard();
  final ShownEntriesMemo _memo = ShownEntriesMemo();
  final LibraryFastScrollModel _fast = LibraryFastScrollModel(1);

  /// Wraps the filter field, to reach the field's own focus node.
  final FocusNode _fieldScope = FocusNode(
    debugLabel: 'PlaylistSongsHost.filterField',
    canRequestFocus: false,
    skipTraversal: true,
  );

  /// A Play or shuffle press is being served: further presses are ignored.
  bool _serving = false;

  late final SelectAllClaim _claim;
  late final PlaylistEditHost _editHost;
  late final PlaylistEntryRemoval _removal;

  /// The rows as drawn by the last build (frozen ones while dragging).
  late ShownEntries _shown;

  @override
  void initState() {
    super.initState();
    _filter.addListener(_onFilterChanged);
    _removal = PlaylistEntryRemoval(
      context: () => context,
      uid: () => _uid,
      rows: () => _shown.rows,
      pageFocus: widget.pageFocus,
    );
    _claim = SelectAllClaim(context, ref);
    _editHost = PlaylistEditHost(
      edit: widget.edit,
      filter: _filter,
      context: () => context,
      uid: () => _uid,
      shown: () => _shown,
      hasEntries: () => widget.detail.entries.isNotEmpty,
      refresh: () {
        if (mounted) setState(() {});
      },
    );
  }

  void _onFilterChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _play({required bool shuffle}) async {
    if (_serving) return;
    setState(() => _serving = true);
    try {
      await playPlaylistPage(
        ref,
        context,
        _uid,
        shuffle: shuffle,
        mounted: () => mounted,
      );
    } finally {
      if (mounted) setState(() => _serving = false);
    }
  }

  String get _uid => widget.detail.summary.uid;

  @override
  void dispose() {
    _editHost.dispose();
    _claim.dispose();
    _sortGuard.close();
    _fast.dispose();
    _fieldScope.dispose();
    _filter.removeListener(_onFilterChanged);
    super.dispose();
  }

  void _toggleFilter() {
    _filter.toggle();
    if (!_filter.open) return;
    focusFilterField(_fieldScope, stillOpen: () => mounted && _filter.open);
  }

  @override
  void syncPageActivity() {
    final editing = widget.edit.editing;
    final empty = widget.detail.entries.isEmpty;
    final onTop = pageOnTop;
    if (editing && (empty || !tickersEnabled) && !widget.edit.dragging) {
      // Nothing left to edit, or an opaque route / tab switch covered the
      // page (a drag in progress ends first; a confirmation dialog above keeps
      // tickers enabled so edit mode stays open).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.edit.exit();
      });
    }
    _claim.sync(onTop && !editing, _shown.playable, () => mounted);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final detail = widget.detail;
    final editing = widget.edit.editing;
    final empty = detail.entries.isEmpty;
    _filter.closeWhenEmpty(empty: empty, alive: () => mounted);
    final stored = ref.watch(playlistTrackSortProvider(_uid));
    final sort = editing ? editModeSort : stored;
    final filter = empty || editing ? '' : _filter.text;
    final shown = _shown =
        _editHost.freeze.frozen ?? _memo.of(detail, sort, filter);
    syncPageActivity();
    final gutter = libraryBarGutter(context);
    final unavailable = detail.unavailableCount;
    final totals = playlistTotals(detail);
    final countText = filter.isNotEmpty
        ? l10n.libraryCountOf(
            shown.distinctCount,
            totals.count,
            l10n.libraryUnitSongs,
          )
        : '${l10n.librarySongCount(totals.count)} · '
              '${formatTotalDuration(l10n, totals.durationMs)}';
    final criterion = sort.primary.criterion;
    final target = _fast.targets.single;
    final fastScroll = _fast.config(
      context,
      ref,
      sections: [shown.sections],
      sort: criterion,
      total: shown.rows.length,
      unit: LibraryUnit.songs,
      songs: true,
      // Dragging a row by hand owns the edge of the list.
      enabled: !editing,
      onTypeAhead: collectionTypeAhead<PlaylistEntryView>(
        () => _shown.rows,
        (e) => playlistTypeAheadKey(e, criterion),
      ),
    );
    final slivers = <Widget>[
      if (empty)
        PlaylistEmptyState(uid: _uid)
      else ...[
        PlaylistListBar(
          target: target,
          countText: countText,
          editLead: editing ? l10n.plScreensEditBarLead(totals.count) : null,
          sort: sort,
          onSortPressed: (anchor) =>
              unawaited(openPlaylistSort(context, _uid, anchor, _sortGuard)),
          onReverse: () => unawaited(reversePlaylistSort(ref, _uid)),
          filterOpen: _filter.open,
          onFilterToggle: _toggleFilter,
        ),
        if (_filter.open)
          // No semantics node: a box among the slivers.
          Focus(
            focusNode: _fieldScope,
            includeSemantics: false,
            child: PlaylistFilterFieldSliver(
              filter: _filter,
              gutter: gutter,
              alive: () => mounted,
            ),
          ),
        if (unavailable > 0 && !editing)
          SliverToBoxAdapter(
            child: PlaylistMissingNote(
              count: unavailable,
              onRemove: () => unawaited(removeUnavailableOnPage(context, _uid)),
            ),
          ),
        SliverToBoxAdapter(
          child: OfflineNote(ids: shown.playable, gutter: gutter),
        ),
        if (shown.rows.isEmpty)
          const PlaylistNoMatchState()
        else
          PlaylistRowsSliver(
            uid: _uid,
            shown: shown,
            playContext: playlistPlayContext(l10n, detail.summary),
            editing: editing,
            fastScroll: target,
            actions: playlistRowActions(
              context,
              l10n,
              uid: _uid,
              isFavorites: _editHost.isFavorites,
              canStep: canReorder(stored, _filter.text),
              rowCount: () => _shown.rows.length,
              onStep: _editHost.step,
              removal: _removal,
              onReorderStart: _editHost.dragStart,
              onReorderItem: _editHost.drop,
            ),
          ),
      ],
      const SelectionInsetSliver(),
    ];
    return Listener(
      onPointerDown: (e) => _editHost.pointerDown(e.pointer),
      onPointerUp: (e) => _editHost.pointerGone(e.pointer),
      onPointerCancel: (e) => _editHost.pointerGone(e.pointer),
      child: widget.builder(context, slivers, _serving, _play, fastScroll),
    );
  }
}
