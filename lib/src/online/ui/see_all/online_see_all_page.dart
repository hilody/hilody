import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/ui/detail/detail_header.dart';
import '../../../library/ui/selection/selection_inset.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/contract/online_card.dart';
import '../../state/browse/browse_key.dart';
import '../../state/browse/browse_queue.dart';
import '../../state/browse/source_page_controller.dart';
import '../../state/browse/tab_state.dart';
import '../../state/detail/online_detail_controller.dart';
import '../../state/genre/genre_key.dart';
import '../../state/paged/paged_page_controller.dart';
import '../../state/search/online_list_key.dart';
import '../../state/search/online_play.dart' show playedIdsProvider;
import '../../state/search/play_queue_cards.dart' show indexOfCard;
import '../../state/see_all/see_all_ref.dart';
import '../../state/see_all/see_all_section.dart';
import '../search/online_locations.dart';
import '../search/online_source_gate.dart';
import '../search/play_feedback.dart';
import '../source/flat_tab.dart';
import 'section_gone.dart';

/// The Xem tất cả page of one section: every card the section loaded, drawn
/// like a flat tab (play bar "N bài", rows or a card grid, "Hết danh sách").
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
  };

  void _playAt(int index, {bool shuffle = false}) {
    final listKey = _listKey;
    if (listKey == null || index < 0 || index >= _queue.length) return;
    playOnlineCard(
      context,
      ref,
      installId: widget.installId,
      listKey: listKey,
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
    var section = _watchSection(key);
    // A refresh can put another section at this index: a new title means
    // the one the page was opened for is gone. Kept here, not in the
    // `select`, so the lookup stays pure.
    if (section != null && (_title ??= section.title) != section.title) {
      section = null;
    }
    // Keeps the playing mark alive for cards that no row listens for.
    ref.watch(playedIdsProvider(listKey));
    if (section == null) return const SectionGone();
    final tab = TabLoaded(
      content: TabFlat(section.cards, ranked: section.ranked),
      rowsLoaded: section.cards.length,
    );
    _queue = browseQueueCards(tab);
    return DetailFrame(
      title: section.title,
      titleInContent: false,
      fallback: OnlineLocations.root,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: FormFactor.of(context) == FormFactor.desktop
                ? KLayout.readable
                : double.infinity,
          ),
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
                onPlayAll: () => _playAt(0),
                onShuffle: () {
                  if (_queue.isEmpty) return;
                  _playAt(math.Random().nextInt(_queue.length), shuffle: true);
                },
                onRetry: () {},
              ),
              const SelectionInsetSliver(),
            ],
          ),
        ),
      ),
    );
  }
}
