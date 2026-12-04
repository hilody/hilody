import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../../library/ui/selection/selection_inset.dart';
import '../../domain/contract/online_card.dart';
import '../../state/search/online_search_controller.dart';
import '../../state/search/online_search_state.dart';
import '../../state/search/online_play.dart'
    show SearchListKey, playedIdsProvider;
import '../../state/search/play_queue_cards.dart';
import '../rows/online_section.dart';
import '../states/failure_style.dart';
import '../states/first_page_states.dart';
import 'config_retry.dart';
import 'online_locations.dart';
import 'paging_footer.dart';
import 'play_feedback.dart';

ThemeData _headingTheme(ThemeData theme) => theme.copyWith(
  textTheme: theme.textTheme.copyWith(
    titleLarge: theme.textTheme.headlineSmall?.copyWith(
      fontWeight: FontWeight.w700,
    ),
  ),
);

/// Scrolling body of the results page: the "Kết quả cho" heading, then the
/// sections in the plugin's order, then the paging footer. Reaching the end
/// of the rows asks for the next page.
class ResultsBody extends ConsumerStatefulWidget {
  const ResultsBody({
    super.key,
    required this.searchKey,
    required this.sourceName,
  });

  final SearchKey searchKey;
  final String sourceName;

  @override
  ConsumerState<ResultsBody> createState() => _ResultsBodyState();
}

class _ResultsBodyState extends ConsumerState<ResultsBody> {
  List<OnlineCard> _queue = const [];
  bool _left = false;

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

  /// Within one viewport of the end: load the next page. The controller
  /// ignores the call while a page is loading and stops paging itself when
  /// pages stop adding rows.
  bool _onMetrics(ScrollMetrics m) {
    if (m.axis == Axis.vertical && m.extentAfter < m.viewportDimension) {
      ref
          .read(onlineSourceSearchProvider(widget.searchKey).notifier)
          .loadMore();
    }
    return false;
  }

  void _retry() =>
      ref.read(onlineSourceSearchProvider(widget.searchKey).notifier).retry();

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
    final view = ref.watch(onlineSourceSearchProvider(widget.searchKey));
    final gutter = libraryGutter(context);
    final l10n = AppLocalizations.of(context);
    // Keeps the "playing" mark alive for every row-less page too (a top
    // card or a shelf plays without any song row listening).
    ref.watch(playedIdsProvider(SearchListKey(widget.searchKey)));
    final results = view is SearchResults ? view : null;
    _queue = results == null ? const [] : playQueueCards(results.sections);
    _leaveWhenGone(view);
    return ConfigRetry(
      searchKey: widget.searchKey,
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) => _onMetrics(n.metrics),
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) => _onMetrics(n.metrics),
          child: CustomScrollView(
            slivers: [
              if (showsResultsHeading(view))
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    gutter,
                    KSpace.x2,
                    gutter,
                    KSpace.x3,
                  ),
                  sliver: SliverToBoxAdapter(
                    // Mockup `.kdt.olrh`: 24/32 w700, the M3 headlineSmall role.
                    // KGridHeading reads titleLarge, so it gets that role
                    // swapped here instead of a new style in kanaru_ui.
                    child: Theme(
                      data: _headingTheme(Theme.of(context)),
                      child: KGridHeading(
                        title: l10n.onlineResultsTitle(widget.searchKey.query),
                      ),
                    ),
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
                if (pagingBandOnTop(results))
                  pagingBandSliver(
                    context,
                    results,
                    searchKey: widget.searchKey,
                    sourceName: widget.sourceName,
                    onRetry: _retry,
                  ),
                for (final section in results.sections)
                  ...onlineSectionSlivers(
                    context,
                    section,
                    listKey: SearchListKey(widget.searchKey),
                    onPlay: _play,
                  ),
                SliverToBoxAdapter(
                  child: PagingFooter(
                    results: results,
                    searchKey: widget.searchKey,
                    sourceName: widget.sourceName,
                    onRetry: _retry,
                  ),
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
