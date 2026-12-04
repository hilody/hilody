import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/selection/selection_inset.dart';
import '../../domain/contract/online_card.dart';
import '../../state/browse/browse_key.dart';
import '../../state/browse/browse_queue.dart';
import '../../state/browse/source_page_controller.dart';
import '../../state/browse/source_page_state.dart';
import '../../state/browse/tab_state.dart';
import '../../state/search/online_play.dart'
    show BrowseListKey, playedIdsProvider;
import '../../state/search/play_queue_cards.dart' show indexOfCard;
import '../search/play_feedback.dart';
import '../states/results_skeleton.dart';
import 'flat_tab.dart';
import 'tab_failure_view.dart';
import 'tab_sections.dart';

/// The body of one tab: loading, failure, empty or loaded. Scroll position is
/// kept by the page storage under this tab's own key; a build reads only
/// this tab's entry, so another tab loading does not redraw it.
class TabPage extends ConsumerStatefulWidget {
  const TabPage({
    super.key,
    required this.pageKey,
    required this.index,
    required this.sourceName,
    this.random,
  });

  final BrowseKey pageKey;
  final int index;
  final String sourceName;

  /// Picks the row shuffle starts at; a test gives a seeded one.
  final math.Random? random;

  @override
  ConsumerState<TabPage> createState() => _TabPageState();
}

class _TabPageState extends ConsumerState<TabPage> {
  List<OnlineCard> _queue = const [];

  BrowseListKey get _listKey => BrowseListKey(widget.pageKey, widget.index);
  SourcePageController get _controller =>
      ref.read(sourcePageProvider(widget.pageKey).notifier);

  void _playAt(int index, {bool shuffle = false}) {
    if (index < 0 || index >= _queue.length) return;
    playOnlineCard(
      context,
      ref,
      installId: widget.pageKey.installId,
      listKey: _listKey,
      sourceName: widget.sourceName,
      queue: _queue,
      index: index,
      shuffle: shuffle,
      mounted: () => mounted,
    );
  }

  void _play(OnlineCard card) => _playAt(indexOfCard(_queue, card));

  void _shuffle() {
    if (_queue.isEmpty) return;
    _playAt(
      (widget.random ?? math.Random()).nextInt(_queue.length),
      shuffle: true,
    );
  }

  /// Within one viewport of the end: ask for the next page of this tab (the
  /// controller ignores it while one loads). Only the selected tab pages: a
  /// neighbour the pager keeps built stays quiet.
  bool _onMetrics(ScrollMetrics m) {
    if (m.axis != Axis.vertical || m.extentAfter >= m.viewportDimension) {
      return false;
    }
    final s = ref.read(sourcePageProvider(widget.pageKey));
    if (s is SourcePageReady && s.selected == widget.index) {
      _controller.loadMore(widget.index);
    }
    return false;
  }

  void _retry() => _controller.retry(widget.index);

  void _retryLazy(int section) {
    _controller
      ..dropLazy(widget.index, section)
      ..requestLazy(widget.index, section);
  }

  @override
  Widget build(BuildContext context) {
    final entry = ref.watch(
      sourcePageProvider(widget.pageKey).select(
        (s) => s is SourcePageReady && widget.index < s.tabs.length
            ? s.tabs[widget.index]
            : null,
      ),
    );
    // Keeps the playing mark alive for cards that no row listens for.
    ref.watch(playedIdsProvider(_listKey));
    if (entry == null) return const SizedBox.shrink();
    final state = entry.state;
    _queue = state is TabLoaded ? browseQueueCards(state) : const [];
    final l10n = AppLocalizations.of(context);
    return NotificationListener<ScrollNotification>(
      onNotification: (n) => _onMetrics(n.metrics),
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) => _onMetrics(n.metrics),
        child: CustomScrollView(
          key: PageStorageKey('online-tab-${widget.index}-${entry.title}'),
          slivers: _slivers(context, l10n, entry),
        ),
      ),
    );
  }

  List<Widget> _slivers(
    BuildContext context,
    AppLocalizations l10n,
    TabEntry entry,
  ) {
    final installId = widget.pageKey.installId;
    final state = entry.state;
    Widget fill(Widget child) => SliverFillRemaining(
      hasScrollBody: true,
      // Centres the message above a floating dock.
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
        child: child,
      ),
    );
    switch (state) {
      case TabIdle() || TabLoading():
        return const [SliverToBoxAdapter(child: ResultsSkeleton())];
      case TabFailed(:final failure, :final retryAt, :final span):
        return tabFailedSlivers(
          context,
          failure: failure,
          retryAt: retryAt,
          span: span,
          tabTitle: entry.title ?? l10n.onlineDiscoverTab,
          installId: installId,
          sourceName: widget.sourceName,
          onRetry: _retry,
        );
      case TabLoaded(:final content):
        final refresh = state.refreshFailure;
        final body = switch (content) {
          TabSections(:final sections) =>
            sectionsHaveContent(sections)
                ? tabSectionSlivers(
                    context,
                    state,
                    sections,
                    listKey: _listKey,
                    onPlay: _play,
                    onNeeded: (i) => _controller.requestLazy(widget.index, i),
                    onGone: (i) => _controller.dropLazy(widget.index, i),
                    onRetry: _retryLazy,
                  )
                : const <Widget>[],
          TabFlat flat =>
            flat.cards.isEmpty && state.next == null
                ? const <Widget>[]
                : flatTabSlivers(
                    context,
                    state,
                    flat,
                    listKey: _listKey,
                    installId: installId,
                    sourceName: widget.sourceName,
                    onPlay: _play,
                    onPlayAll: () => _playAt(0),
                    onShuffle: _shuffle,
                    onRetry: _retry,
                  ),
        };
        return [
          if (refresh != null)
            refreshBandSliver(
              context,
              refresh,
              installId: installId,
              sourceName: widget.sourceName,
              tabTitle: entry.title ?? l10n.onlineDiscoverTab,
              onRetry: _retry,
            ),
          if (body.isEmpty)
            fill(KEmpty(icon: KIcons.musicOff, message: l10n.onlineTabEmpty))
          else
            ...body,
          if (body.isNotEmpty) const SelectionInsetSliver(),
        ];
    }
  }
}
