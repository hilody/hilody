import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/ui/detail/detail_header.dart';
import '../../../library/ui/selection/selection_inset.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/contract/online_card.dart';
import '../../state/browse/browse_key.dart';
import '../../state/browse/browse_queue.dart';
import '../../state/browse/source_page_controller.dart';
import '../../state/browse/tab_state.dart';
import '../../state/detail/detail_state.dart' show DetailLoaded;
import '../../state/detail/online_detail_controller.dart';
import '../../state/genre/genre_key.dart';
import '../../state/paged/paged_page_controller.dart';
import '../../state/search/online_list_key.dart';
import '../../state/search/online_search_controller.dart'
    show SearchKey, onlineSourceSearchProvider;
import '../../state/search/online_play.dart'
    show OnlinePlayPage, playedIdsProvider;
import '../../state/search/play_queue_cards.dart' show indexOfCard;
import '../../state/see_all/see_all_ref.dart';
import '../../state/see_all/see_all_section.dart';
import '../search/online_locations.dart';
import '../search/online_source_gate.dart';
import '../source/flat_tab.dart';
import '../states/paged_play.dart';
import 'section_gone.dart';

/// The Xem tất cả page of one section: every card the section loaded, drawn
/// like a flat tab (play bar "N bài", rows or a card grid, "Hết danh sách"
/// unless its tab may still add to it).
/// It never loads anything: the cards come from the owner page's state.
class OnlineSeeAllPage extends StatelessWidget {
  const OnlineSeeAllPage({
    super.key,
    required this.installId,
    required this.seeAll,
  });

  final String installId;
  final SeeAllRef seeAll;

  @override
  Widget build(BuildContext context) => OnlineSourceGate(
    installId: installId,
    builder: (context, sourceName) =>
        _Loaded(installId: installId, seeAll: seeAll, sourceName: sourceName),
  );
}

class _Loaded extends ConsumerStatefulWidget {
  const _Loaded({
    required this.installId,
    required this.seeAll,
    required this.sourceName,
  });

  final String installId;
  final SeeAllRef seeAll;
  final String sourceName;

  @override
  ConsumerState<_Loaded> createState() => _LoadedState();
}

class _LoadedState extends ConsumerState<_Loaded> {
  List<OnlineCard> _queue = const [];
  OnlineListKey? _listKey;

  /// The title the section had when the page first showed it.
  String? _title;

  /// The title of the owner album, playlist or artist page, as the last build
  /// read it from the owner's state. A press can only come from a drawn
  /// section, which exists only while that state is loaded, so it is set.
  String? _ownerTitle;

  /// The owner page a Xem tất cả of an album, playlist or artist page comes
  /// from, to name the queue; null for any other owner.
  OnlinePlayPage? get _page => switch (widget.seeAll) {
    DetailSeeAll(:final kind) => (kind: kind, title: _ownerTitle ?? ''),
    _ => null,
  };

  /// The section as its owner's state holds it now. `select` keeps the
  /// build quiet while other tabs or sections change.
  SeeAllSection? _watchSection(BrowseKey key) => switch (widget.seeAll) {
    TabSeeAll(:final tab, :final section) => ref.watch(
      sourcePageProvider(key).select((s) => tabSeeAllSection(s, tab, section)),
    ),
    DetailSeeAll(:final kind, :final id, :final section) => ref.watch(
      onlineDetailProvider((browse: key, kind: kind, id: id)).select(
        (s) => detailSeeAllSection(
          s,
          section,
          cutLists: kind == OnlineCardKind.artist,
        ),
      ),
    ),
    GenreSeeAll(:final input, :final section) => ref.watch(
      onlinePagedPageProvider(genrePageKey(key, input))
          .select((s) => pagedSeeAllSection(s, section)),
    ),
    SearchSeeAll(:final query, :final section) => _watchSearch((
      installId: key.installId,
      query: query,
    ), section),
  };

  /// The search results only while a search of that query is alive; never
  /// creates one (a link must not start a plugin run), so without it the
  /// section is gone.
  SeeAllSection? _watchSearch(SearchKey search, int section) =>
      ref.watch(onlineSourceSearchProvider(search).exists)
      ? ref.watch(
          onlineSourceSearchProvider(search)
              .select((s) => searchSeeAllSection(s, section)),
        )
      : null;

  void _playAt(int? index, {bool shuffle = false}) {
    final listKey = _listKey;
    if (listKey == null) return;
    playPagedAt(
      context,
      ref,
      installId: widget.installId,
      listKey: listKey,
      page: _page,
      sourceName: widget.sourceName,
      queue: _queue,
      index: index,
      shuffle: shuffle,
      mounted: () => mounted,
    );
  }

  @override
  Widget build(BuildContext context) {
    final row = ref.watch(installedPluginProvider(widget.installId)).value;
    if (row == null) return const SizedBox.shrink();
    final BrowseKey key = (
      installId: widget.installId,
      installedAt: row.installedAt,
      packageSha256: row.packageSha256,
    );
    final listKey = SeeAllListKey(widget.seeAll, key);
    _listKey = listKey;
    if (widget.seeAll case DetailSeeAll(:final kind, :final id)) {
      final owner = ref.watch(
        onlineDetailProvider((browse: key, kind: kind, id: id))
            .select((s) => s is DetailLoaded ? s.header.title : null),
      );
      if (owner != null) _ownerTitle = owner;
    }
    var section = _watchSection(key);
    // A refresh can put another section at this index: a new title means
    // the one the page was opened for is gone. Kept here, not in the
    // `select`, so the lookup stays pure.
    if (section != null && (_title ??= section.title) != section.title) {
      section = null;
    }
    final mayGrow = switch (widget.seeAll) {
      TabSeeAll(:final tab, section: final at) => ref.watch(
        sourcePageProvider(key).select((s) => tabSectionMayGrow(s, tab, at)),
      ),
      _ => false,
    };
    // Keeps the playing mark alive for cards that no row listens for.
    ref.watch(playedIdsProvider(listKey));
    if (section == null) return const SectionGone();
    final tab = TabLoaded(
      content: TabFlat(section.cards, ranked: section.ranked),
      rowsLoaded: section.cards.length,
      // Only says that there is more ("200+ bài"); nothing is loaded here.
      next: mayGrow ? '' : null,
    );
    _queue = browseQueueCards(tab);
    return DetailFrame(
      shellActions: false,
      title: section.title,
      titleInContent: false,
      fallback: OnlineLocations.root,
      child: CustomScrollView(
        slivers: [
          ...flatTabSlivers(
            context,
            tab,
            tab.content as TabFlat,
            listKey: listKey,
            installId: widget.installId,
            sourceName: widget.sourceName,
            onPlay: (card) => _playAt(indexOfCard(_queue, card)),
            onPlayAll: () => _playAt(null),
            onShuffle: () => playPagedShuffle(
              context,
              ref,
              installId: widget.installId,
              listKey: listKey,
              page: _page,
              sourceName: widget.sourceName,
              queue: _queue,
              mounted: () => mounted,
            ),
            onRetry: () {},
            footerShown: !mayGrow,
          ),
          const SelectionInsetSliver(),
        ],
      ),
    );
  }
}
