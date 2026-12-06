import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/ui/selection/selection_inset.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_page.dart';
import '../../state/online_data_providers.dart' show onlineCapabilitiesProvider;
import '../../state/search/online_search_controller.dart';
import '../../state/search/online_search_state.dart';
import '../../state/search/online_play.dart'
    show SearchListKey, playedIdsProvider;
import '../../state/search/play_queue_cards.dart';
import '../menus/online_menu_actions.dart';
import '../states/failure_style.dart';
import '../states/first_page_states.dart';
import 'config_retry.dart';
import 'online_locations.dart';
import 'play_feedback.dart';
import 'results_heading.dart';
import 'results_slivers.dart';
import 'results_chips.dart';

/// Scrolling body of the results page: the "Kết quả cho" heading, then the
/// sections in the plugin's order, then the paging footer. Reaching the end
/// of the rows asks for the next page.
class ResultsBody extends ConsumerStatefulWidget {
  const ResultsBody({
    super.key,
    required this.searchKey,
    required this.sourceName,
    this.chip,
    this.onChip,
  });

  final SearchKey searchKey;
  final String sourceName;

  /// The chosen filter input; null = the unfiltered answer.
  final String? chip;

  /// Called with the input of a chip chosen here (a `›` of a cut list); the
  /// owner of the chip state applies it. Null = chips are not offered.
  final ValueChanged<String?>? onChip;

  @override
  ConsumerState<ResultsBody> createState() => _ResultsBodyState();
}

class _ResultsBodyState extends ConsumerState<ResultsBody> {
  List<OnlineCard> _queue = const [];
  bool _left = false;
  final _scroll = ScrollController();

  /// Ends the radio run with the page.
  final _radioCancel = RunCancel();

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
    _radioCancel.cancel();
    _scroll.dispose();
    super.dispose();
  }

  /// The search of the chosen chip.
  NotifierProvider<OnlineSearchController, OnlineSearchView> get _provider =>
      searchProviderFor(widget.searchKey, widget.chip);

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

  void _radio(OnlineCard seed) => unawaited(
    OnlineMenuActions(
      ProviderScope.containerOf(context, listen: false),
      widget.searchKey.installId,
    ).radio(context, seed, widget.sourceName, cancel: _radioCancel),
  );

  /// Within one viewport of the end: load the next page. The controller
  /// ignores the call while a page is loading and stops paging itself when
  /// pages stop adding rows.
  bool _onMetrics(ScrollMetrics m) {
    if (m.axis == Axis.vertical && m.extentAfter < m.viewportDimension) {
      ref.read(_provider.notifier).loadMore();
    }
    return false;
  }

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

  /// A plugin that is gone leaves the page, once, after the frame.
  void _leaveWhenGone(OnlineSearchView view) {
    if (_left || !_isGone(view)) {
      return;
    }
    _left = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.go(OnlineLocations.root);
    });
  }

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(_provider);
    // Chips come from the unfiltered answer, watched whatever the chip is so
    // the row stays while a chip loads or fails.
    final filters = ref.watch(
      onlineSourceSearchProvider(widget.searchKey)
          .select((v) => v is SearchResults ? v.filters : const <PageFilter>[]),
    );
    final chipInputs = {for (final f in filters) f.input};
    // Keeps the "playing" mark alive for every row-less page too (a top
    // card or a shelf plays without any song row listening).
    ref.watch(playedIdsProvider(SearchListKey(widget.searchKey)));
    final related = ref.watch(
      onlineCapabilitiesProvider(widget.searchKey.installId)
          .select((c) => c?.related ?? false),
    );
    final results = view is SearchResults ? view : null;
    _queue = results == null
        ? const []
        : playQueueCards(searchShownSections(results.sections, chipInputs));
    _leaveWhenGone(view);
    final heading = showsResultsHeading(view, chipChosen: widget.chip != null);
    return ConfigRetry(
      searchKey: widget.searchKey,
      filter: widget.chip,
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) => _onMetrics(n.metrics),
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) => _onMetrics(n.metrics),
          child: CustomScrollView(
            controller: _scroll,
            slivers: [
              if (heading)
                resultsHeadingSliver(context, widget.searchKey.query),
              if (heading && filters.isNotEmpty && widget.onChip != null)
                SliverToBoxAdapter(
                  child: ResultsChips(
                    filters: filters,
                    chip: widget.chip,
                    sourceName: widget.sourceName,
                    onChip: widget.onChip!,
                  ),
                ),
              ...firstPageSlivers(
                context,
                view,
                searchKey: widget.searchKey,
                sourceName: widget.sourceName,
                onRetry: _retry,
              ),
              if (results != null) ...[
                ...resultsSlivers(
                  context,
                  results,
                  searchKey: widget.searchKey,
                  sourceName: widget.sourceName,
                  chipInputs: chipInputs,
                  onChip: widget.onChip,
                  onPlay: _play,
                  onRadio: related ? _radio : null,
                  onRetry: _retry,
                ),
                const SelectionInsetSliver(),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
