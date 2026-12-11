import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../media/domain/play_context.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/browse/list_sections.dart';
import '../../domain/browse/list_sort.dart';
import '../../domain/browse/sort_order.dart';
import '../../domain/browse/song_scope.dart';
import '../../state/browse/selection_providers.dart';
import '../../state/browse/song_list_providers.dart';
import '../../state/browse/track_window.dart';
import '../../state/browse/type_ahead_providers.dart';
import '../browse/library_fast_scroll.dart';
import '../browse/library_list_scaffold.dart';
import '../collections/album_tile.dart'
    show albumCardMaxWidth, albumCardSpacing;
import '../menus/menu_origin.dart';
import '../selection/selection_inset.dart';
import '../selection/selection_shortcuts.dart';
import 'song_grid_card.dart';
import 'song_row_placeholder.dart';
import 'song_tile.dart';

/// A list of rows before the songs in the same scroll view (the sub-folders of
/// a folder level) that the fast scroller covers together with the songs: one
/// scroll bar over both, groups of both in the jump sheet.
class SongListLead {
  const SongListLead({
    required this.count,
    required this.sections,
    required this.sort,
    required this.slivers,
    this.onTypeAhead,
  });

  /// Rows the lead holds.
  final int count;

  /// Groups of the lead's rows, in row order.
  final ListSections sections;

  /// What the lead's rows are ordered by (names the sort in the jump sheet).
  final SortCriterion sort;

  /// The lead's slivers; [target] goes to the one that holds the rows.
  final List<Widget> Function(KFastScrollTargetController target) slivers;

  /// Index among the lead's own rows for a typed prefix, or null. Tried before
  /// the songs (the lead comes first on screen).
  final Future<int?> Function(String prefix)? onTypeAhead;
}

/// Windowed list of the songs of a scope, in a sort, narrowed by a filter.
///
/// Ids come from [songIdsProvider]; rows are read a page at a time by a
/// [TrackWindow] for the range the list has built (cache extent included).
/// A row is cached by track id, so the tile painted at `i` is always
/// `window.ids[i]` and a tap plays exactly that track, also while a scan
/// reorders the list under the user's finger.
///
/// The list owns its scroll view and wraps it in the fast scroller: groups
/// come from [songListDataProvider] (the same read as the ids), the desktop
/// type-ahead asks the database for the first matching track and finds its row
/// through the window. [lead] adds rows before the songs, [leadingSlivers]
/// plain slivers (a header). While the page is the one on screen, the list
/// registers its ids as the target of "select all"; an offstage page does not.
class SongList extends ConsumerStatefulWidget {
  const SongList({
    super.key,
    required this.scope,
    required this.sort,
    required this.filter,
    required this.playContext,
    this.showNumber = false,
    this.grid = false,
    this.lead,
    this.leadingSlivers = const [],
  });

  final SongScope scope;
  final SortOrder sort;
  final String filter;
  final PlayContext playContext;
  final bool showNumber;

  /// Song cards in a grid (the Songs tab's grid view) instead of rows.
  final bool grid;
  final SongListLead? lead;

  /// Slivers after the [lead] and before the songs.
  final List<Widget> leadingSlivers;

  @override
  ConsumerState<SongList> createState() => _SongListState();
}

class _SongListState extends ConsumerState<SongList> {
  /// The songs' window, for the type-ahead's id to row lookup.
  TrackWindow? _window;

  /// The last loaded groups and count, and the scope they belong to.
  ListSections _sections = ListSections.none;
  int _songs = 0;
  SongScope? _dataScope;

  SongListKey get _key =>
      (scope: widget.scope, sort: widget.sort, filter: widget.filter);

  Future<int?> _typeAhead(String prefix) async {
    final lead = widget.lead;
    final leadFound = await lead?.onTypeAhead?.call(prefix);
    if (leadFound != null) return leadFound;
    if (!mounted) return null;
    final key = _key;
    final id = await ref.read(songTypeAheadProvider)(key, prefix);
    final window = _window;
    if (!mounted || id == null || window == null || key != _key) return null;
    // The window must hold this key's list: after a sort or filter change it
    // keeps the old order until the new ids arrive, and the id (found in the
    // new order) would land on a wrong row.
    final ids = ref.read(songIdsProvider(key)).value;
    if (ids == null || !identical(ids, window.ids)) return null;
    final i = window.indexOf(id);
    return i < 0 ? null : (lead?.count ?? 0) + i;
  }

  @override
  Widget build(BuildContext context) {
    final lead = widget.lead;
    if (_dataScope != widget.scope) {
      _dataScope = widget.scope;
      _sections = ListSections.none;
      _songs = 0;
    }
    // Keep the last groups and count while the next sort or filter loads, so
    // the bubble and sheet stay with the rows still on screen.
    final data = ref.watch(songListDataProvider(_key)).value;
    if (data != null) {
      _sections = data.sections;
      _songs = data.ids.length;
    }
    final songSections = _sections;
    final songs = _songs;
    return LibraryFastScroll(
      targetCount: lead == null ? 1 : 2,
      sections: [?lead?.sections, songSections],
      sort: lead?.sort ?? widget.sort.primary.criterion,
      total: songs + (lead?.count ?? 0),
      unit: lead == null ? LibraryUnit.songs : LibraryUnit.items,
      songs: true,
      onTypeAhead: _typeAhead,
      builder: (context, controller, targets) => CustomScrollView(
        controller: controller,
        slivers: [
          if (lead != null) ...lead.slivers(targets.first),
          ...widget.leadingSlivers,
          SongSlivers(
            scope: widget.scope,
            sort: widget.sort,
            filter: widget.filter,
            playContext: widget.playContext,
            showNumber: widget.showNumber,
            grid: widget.grid,
            fastScroll: targets.last,
            onWindow: (w) => _window = w,
          ),
          const SelectionInsetSliver(),
        ],
      ),
    );
  }
}

/// The rows of a song list as one sliver, for pages that put them in a scroll
/// view of their own (album and artist pages, with a header and a sticky bar
/// before them). Owns the [TrackWindow], the select-all registration and the
/// failed-page retry rows, exactly as [SongList] describes.
class SongSlivers extends ConsumerStatefulWidget {
  const SongSlivers({
    super.key,
    required this.scope,
    required this.sort,
    required this.filter,
    required this.playContext,
    this.showNumber = false,
    this.showAlbum = true,
    this.numberMax,
    this.grid = false,
    this.fastScroll,
    this.onWindow,
  });

  final SongScope scope;
  final SortOrder sort;
  final String filter;
  final PlayContext playContext;
  final bool showNumber;

  /// Told where the rows sit, for a fast scroller over the scroll view; also
  /// puts every row in the scroller's focus hand-over. Null: not scrolled
  /// fast.
  final KFastScrollTargetController? fastScroll;

  /// Called once with the list's [TrackWindow] (a type-ahead finds the row of
  /// a track through it).
  final void Function(TrackWindow window)? onWindow;

  /// False leaves every row's third line empty (an album page).
  final bool showAlbum;

  /// The largest track number of the list, for the number column width.
  final int? numberMax;

  /// Song cards in a grid instead of rows (same window, same selection).
  final bool grid;

  @override
  ConsumerState<SongSlivers> createState() => _SongSliversState();
}

class _SongSliversState extends ConsumerState<SongSlivers> {
  late final TrackWindow _window = TrackWindow(
    load: (ids) => ref.read(trackRowLoaderProvider)(ids),
    onChanged: () {
      if (mounted) setState(() {});
    },
  );
  late final ActiveTrackList _active;

  /// Ctrl+A while this list is the one on screen.
  late final SelectAllShortcut _selectAll;

  /// The id list last handed to the window.
  List<TrackId>? _fed;

  /// Scope the window's ids belong to.
  SongScope? _scope;

  /// The id list last registered as the select-all target.
  List<TrackId>? _registered;

  @override
  void initState() {
    super.initState();
    _active = ref.read(activeTrackListProvider.notifier);
    widget.onWindow?.call(_window);
    _selectAll = SelectAllShortcut(
      context,
      ProviderScope.containerOf(context, listen: false),
    );
  }

  @override
  void dispose() {
    final registered = _registered;
    _selectAll.detach();
    _window.dispose();
    if (registered != null) {
      // Not while the tree is being torn down: listeners rebuild widgets.
      Future.microtask(() => _active.clear(registered));
    }
    super.dispose();
  }

  void _syncActive(bool current) {
    if (current) {
      _selectAll.attach();
    } else {
      _selectAll.detach();
    }
    final ids = _window.ids;
    if (current && !identical(_registered, ids)) {
      _registered = ids;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(_registered, ids)) _active.set(ids);
      });
    } else if (!current && _registered != null) {
      final old = _registered!;
      _registered = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _active.clear(old));
    }
  }

  @override
  Widget build(BuildContext context) {
    final key = (scope: widget.scope, sort: widget.sort, filter: widget.filter);
    if (_scope != widget.scope) {
      // Other tracks altogether: never show (or play) the old scope's rows
      // while the new ids load.
      _scope = widget.scope;
      _fed = null;
      _window.setIds(const []);
    }
    final fresh = ref.watch(songIdsProvider(key)).value;
    if (fresh != null && !identical(fresh, _fed)) {
      _fed = fresh;
      _window.setIds(fresh);
    }
    // A cover or title changed while the order stayed.
    ref.listen(songRowsRevisionProvider, (_, next) {
      if (next.hasValue) _window.invalidate();
    });
    _syncActive(
      (ModalRoute.isCurrentOf(context) ?? true) &&
          TickerMode.valuesOf(context).enabled,
    );

    final ids = _window.ids;
    if (widget.grid) return _grid(context, ids);
    final extent = KMediaCard.extentOf(MediaQuery.textScalerOf(context));
    final gutter = libraryRowGutter(context);
    final origin = MenuOrigin.ofScope(widget.scope);
    final target = widget.fastScroll;
    final list = SliverPadding(
      padding: EdgeInsets.fromLTRB(gutter, 0, gutter, KSpace.x4),
      sliver: SliverFixedExtentList(
        itemExtent: extent,
        delegate: _WindowDelegate(
          count: ids.length,
          onLayout: _window.viewport,
          builder: (context, i) {
            final info = _window.rowAt(i);
            if (info == null) {
              return _window.isFailed(i)
                  ? SongRowFailed(extent: extent, onRetry: _window.invalidate)
                  : SongRowPlaceholder(
                      numbered: widget.showNumber,
                      numberMax: widget.numberMax,
                    );
            }
            // Keyed by track: a row whose index now holds another song
            // starts over, so a swipe begun on the old one never acts on
            // the new one.
            final tile = SongTile(
              key: ValueKey(info.id),
              info: info,
              index: i,
              ids: ids,
              playContext: widget.playContext,
              showNumber: widget.showNumber,
              showAlbum: widget.showAlbum,
              numberMax: widget.numberMax,
              origin: origin,
            );
            return target == null
                ? tile
                : KFastScrollRowFocus(index: i, child: tile);
          },
        ),
      ),
    );
    if (target == null) return SliverMainAxisGroup(slivers: [list]);
    // No group around it: the target reads the sliver's own start.
    return KFastScrollTarget(
      controller: target,
      itemCount: ids.length,
      itemExtent: extent,
      sliver: list,
    );
  }
}

/// The grid half of [_SongSliversState]: filled song cards sized like the
/// album grid, in the page gutter.
extension on _SongSliversState {
  Widget _grid(BuildContext context, List<TrackId> ids) {
    final gutter = libraryGutter(context);
    final origin = MenuOrigin.ofScope(widget.scope);
    final target = widget.fastScroll;
    final grid = SliverPadding(
      padding: const EdgeInsets.only(bottom: KSpace.x4),
      sliver: KCollectionGrid(
        fastScrollTarget: target,
        itemCount: ids.length,
        maxTileWidth: albumCardMaxWidth,
        spacing: albumCardSpacing,
        footerExtent: KGridCard.footerExtent(
          MediaQuery.textScalerOf(context),
          filled: true,
          detail: true,
        ),
        padding: EdgeInsets.symmetric(horizontal: gutter),
        onLayout: _window.viewport,
        itemBuilder: (context, i) {
          final info = _window.rowAt(i);
          if (info == null) {
            return SongGridCardPlaceholder(
              onRetry: _window.isFailed(i) ? _window.invalidate : null,
            );
          }
          // Keyed by track, as the rows are.
          final card = SongGridCard(
            key: ValueKey(info.id),
            info: info,
            index: i,
            ids: ids,
            playContext: widget.playContext,
            origin: origin,
          );
          return target == null
              ? card
              : KFastScrollRowFocus(index: i, child: card);
        },
      ),
    );
    return target == null
        ? grid
        : KFastScrollTarget(controller: target, sliver: grid);
  }
}

/// Builds rows lazily and reports the range it built after each layout, which
/// is what the window reads pages for.
class _WindowDelegate extends SliverChildBuilderDelegate {
  _WindowDelegate({
    required int count,
    required this.onLayout,
    required NullableIndexedWidgetBuilder builder,
  }) : super(builder, childCount: count, addAutomaticKeepAlives: false);

  final void Function(int first, int last) onLayout;

  @override
  void didFinishLayout(int firstIndex, int lastIndex) =>
      onLayout(firstIndex, lastIndex);
}
