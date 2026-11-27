import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../domain/contract/online_card.dart';
import '../../state/search/online_search_controller.dart';
import '../../state/search/online_search_state.dart';
import '../../state/search/play_queue_cards.dart';
import '../rows/online_section.dart';
import 'paging_footer.dart';
import 'play_feedback.dart';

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

  void _play(OnlineCard card) {
    final index = indexOfCard(_queue, card);
    if (index < 0) return;
    playOnlineCard(
      context,
      ref,
      key: widget.searchKey,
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
      ref.read(onlineSearchProvider(widget.searchKey).notifier).loadMore();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(onlineSearchProvider(widget.searchKey));
    final gutter = libraryGutter(context);
    final l10n = AppLocalizations.of(context);
    final results = view is SearchResults ? view : null;
    _queue = results == null ? const [] : playQueueCards(results.sections);
    // Loading shows the heading only; empty and failed states come with the
    // failure views.
    final showHeading = view is SearchLoading || results != null;
    return NotificationListener<ScrollNotification>(
      onNotification: (n) => _onMetrics(n.metrics),
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) => _onMetrics(n.metrics),
        child: CustomScrollView(
          slivers: [
            if (showHeading)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  gutter,
                  KSpace.x2,
                  gutter,
                  KSpace.x3,
                ),
                sliver: SliverToBoxAdapter(
                  child: KGridHeading(
                    title: l10n.onlineResultsTitle(widget.searchKey.query),
                  ),
                ),
              ),
            if (results != null) ...[
              for (final section in results.sections)
                ...onlineSectionSlivers(
                  context,
                  section,
                  searchKey: widget.searchKey,
                  onPlay: _play,
                ),
              SliverToBoxAdapter(child: PagingFooter(results: results)),
            ],
          ],
        ),
      ),
    );
  }
}
