import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/ui/selection/selection_inset.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_page.dart';
import '../../domain/results/chip_cards.dart';
import '../../domain/results/result_kind.dart';
import '../../state/search/online_search_controller.dart';
import '../../state/search/online_search_state.dart';
import '../../state/search/online_play.dart'
    show SearchListKey, playedIdsProvider;
import '../../state/search/play_queue_cards.dart';
import '../results/result_chip.dart';
import '../results/results_chips.dart';
import '../results/results_slivers.dart';
import '../states/failure_style.dart';
import '../states/first_page_states.dart';
import '../states/near_end_listener.dart';
import '../states/paged_play.dart';
import 'config_watch.dart';
import 'online_leave.dart';
import 'play_feedback.dart';
import 'results_heading.dart';

/// Scrolling body of the results page: the "Kết quả cho" heading, the chips,
/// then the parts of "Tất cả" or the cards of the chosen chip. Reaching the
/// end of a chip's cards asks for the next page.
class ResultsBody extends ConsumerStatefulWidget {
  const ResultsBody({
    super.key,
    required this.searchKey,
    required this.sourceName,
    this.chip,
    required this.onChip,
  });

  final SearchKey searchKey;
  final String sourceName;

  /// The chosen chip; null = "Tất cả".
  final ResultChip? chip;

  /// Called with a chip chosen here (the line of chips or a `›`); the owner
  /// of the chip state applies it.
  final ValueChanged<ResultChip?> onChip;

  @override
  ConsumerState<ResultsBody> createState() => _ResultsBodyState();
}

class _ResultsBodyState extends ConsumerState<ResultsBody> {
  List<OnlineCard> _queue = const [];
  final _scroll = ScrollController();

  /// The filter of the chosen chip, as the last build read it.
  String? _filter;

  @override
  void didUpdateWidget(ResultsBody old) {
    super.didUpdateWidget(old);
    // A new chip starts at the top, whatever the old one had scrolled to.
    if (old.chip != widget.chip) {
      // After the frame: a jump while building would send scroll
      // notifications that load a page of the new chip mid-build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// The search of the chosen chip.
  NotifierProvider<OnlineSearchController, OnlineSearchView> get _provider =>
      searchProviderFor(widget.searchKey, _filter);

  void _play(OnlineCard card) {
    final index = indexOfCard(_queue, card);
    if (index < 0) return;
    playOnlineCard(
      context,
      ref,
      installId: widget.searchKey.installId,
      listKey: SearchListKey(widget.searchKey),
      sourceName: widget.sourceName,
      queue: _queue,
      index: index,
      mounted: () => mounted,
    );
  }

  void _playAll() => playPagedAt(
    context,
    ref,
    installId: widget.searchKey.installId,
    listKey: SearchListKey(widget.searchKey),
    page: null,
    sourceName: widget.sourceName,
    queue: _queue,
    index: null,
    mounted: () => mounted,
  );

  void _shuffle() => playPagedShuffle(
    context,
    ref,
    installId: widget.searchKey.installId,
    listKey: SearchListKey(widget.searchKey),
    page: null,
    sourceName: widget.sourceName,
    queue: _queue,
    mounted: () => mounted,
  );

  void _retry() => ref.read(_provider.notifier).retry();

  bool _isGone(OnlineSearchView view) {
    final failure = switch (view) {
      SearchFailed(:final failure) => failure,
      SearchResults(paging: PagingFailed(:final failure)) => failure,
      _ => null,
    };
    return failure != null &&
        failureStyleOf(failure.kind) == OnlineFailureStyle.pluginMissing;
  }

  @override
  Widget build(BuildContext context) {
    final chip = widget.chip;
    final kind = chip?.kind;
    // Watched whatever the chip is: the chips and the cards already seen come
    // from the unfiltered answer, and stay while a chip loads or fails.
    final unfiltered = ref.watch(onlineSourceSearchProvider(widget.searchKey));
    final filter = _filter = chipFilter(chip, unfiltered);
    final view = ref.watch(_provider);
    // A plugin that is gone leaves the page, once it is the one on screen.
    if (_isGone(view)) return const OnlineLeaveAfterFrame();
    // Keeps the "playing" mark alive for every row-less page too (a top
    // card plays without any song row listening).
    ref.watch(playedIdsProvider(SearchListKey(widget.searchKey)));
    final seen = unfiltered is SearchResults ? unfiltered : null;
    final results = view is SearchResults ? view : null;
    final cards = kind == null
        ? const <OnlineCard>[]
        : chipCards(kind, seen?.sections ?? const [], [
            if (filter != null) ...?results?.sections,
          ]);
    _queue = playQueueCards(switch (chip) {
      null => _overviewQueue(results),
      (kind: null, input: _) => results?.sections ?? const [],
      _ => [PageSection(layout: SectionLayout.list, cards: cards)],
    });
    final heading = showsChipHeading(chip, unfiltered, view);
    // A kind the source has no filter for pages the general search, one page
    // for each scroll of the user: its rows may never reach the end. So does a
    // filter that answers other kinds too, whose pages may add nothing here.
    final byScroll =
        kind != null &&
        (filter == null ||
            (results?.sections.any(
                  (s) => s.cards.any((c) => resultKindOf(c.kind) != kind),
                ) ??
                false));
    return ConfigWatch(
      installId: widget.searchKey.installId,
      identity: (widget.searchKey, filter),
      onFixed: () => ref.read(_provider.notifier).onConfigChanged(),
      // Ignored while a page loads or failed; pages that stop adding rows end
      // the paging.
      child: NearEndListener(
        byScroll: byScroll,
        onNearEnd: () {
          // "Tất cả" shows a fixed cut of each kind: nothing to page.
          if (chip != null) ref.read(_provider.notifier).loadMore();
        },
        child: CustomScrollView(
          controller: _scroll,
          // A short list must still take the scroll that asks for more.
          physics: byScroll ? const AlwaysScrollableScrollPhysics() : null,
          slivers: [
            if (heading) resultsHeadingSliver(context, widget.searchKey.query),
            if (heading && seen != null && resultChips(seen).isNotEmpty)
              SliverToBoxAdapter(
                child: ResultsChips(
                  results: seen,
                  chip: chip,
                  sourceName: widget.sourceName,
                  onChip: widget.onChip,
                ),
              ),
            ...switch (chip) {
              null when results != null => [
                ...overviewSlivers(
                  context,
                  results,
                  searchKey: widget.searchKey,
                  onPlay: _play,
                  onKind: (k) => widget.onChip((kind: k, input: null)),
                ),
              ],
              null => firstPageSlivers(
                context,
                view,
                searchKey: widget.searchKey,
                sourceName: widget.sourceName,
                onRetry: _retry,
              ),
              (kind: null, input: _) => ownFilterSlivers(
                context,
                view,
                searchKey: widget.searchKey,
                sourceName: widget.sourceName,
                onPlay: _play,
                onRetry: _retry,
              ),
              _ => kindSlivers(
                context,
                view,
                kind: kind!,
                cards: cards,
                autoPages: !byScroll,
                searchKey: widget.searchKey,
                sourceName: widget.sourceName,
                onPlay: _play,
                onPlayAll: _playAll,
                onShuffle: _shuffle,
                onRetry: _retry,
              ),
            },
            if (results != null || cards.isNotEmpty)
              const SelectionInsetSliver(),
          ],
        ),
      ),
    );
  }

  /// The queue of "Tất cả": the top result, then the songs listed under it.
  List<PageSection> _overviewQueue(SearchResults? results) {
    if (results == null) return const [];
    final overview = resultOverview(results.sections);
    return [
      ...overview.top,
      PageSection(
        layout: SectionLayout.list,
        cards: overview.parts[ResultKind.songs] ?? const [],
      ),
    ];
  }
}
