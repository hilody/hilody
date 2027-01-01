import 'dart:math' as math;

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_page.dart' show SectionLayout;
import '../../state/browse/browse_key.dart';
import '../../state/browse/browse_queue.dart';
import '../../state/browse/source_page_controller.dart';
import '../../state/browse/source_page_state.dart';
import '../../state/browse/tab_state.dart';
import '../../state/search/online_search_state.dart' show PagingIdle;
import '../../state/search/online_play.dart'
    show BrowseListKey, playedIdsProvider;
import '../../state/see_all/see_all_ref.dart';
import '../../state/search/play_queue_cards.dart' show indexOfCard;
import '../match/info_source_note.dart';
import '../see_all/section_opener.dart';
import '../search/play_feedback.dart';
import '../states/results_skeleton.dart';
import 'tab_failure_view.dart';
import 'tab_body_slivers.dart';

/// Later pages in a row that may add no height before the tab stops asking by
/// itself (a plugin can answer empty pages up to the page limit).
const _maxIdlePages = 3;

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

  /// A zero sliver: its context finds the scroll position after a page.
  final _tail = GlobalKey();
  TabLoaded? _seen;
  bool _selected = false;
  int _idle = 0;

  bool get _stalled => _idle >= _maxIdlePages;

  BrowseListKey get _listKey => BrowseListKey(widget.pageKey, widget.index);
  SourcePageController get _controller =>
      ref.read(sourcePageProvider(widget.pageKey).notifier);

  void _playAt(int? index, {bool shuffle = false}) {
    final first = index ?? 0;
    if (first < 0 || first >= _queue.length) return;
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
    if (_stalled) return false;
    final s = ref.read(sourcePageProvider(widget.pageKey));
    if (s is SourcePageReady && s.selected == widget.index) {
      _controller.loadMore(widget.index);
    }
    return false;
  }

  /// A page that leaves the tab as tall as before, or content shorter than
  /// the window, sends no scroll notification: look again after each answer
  /// and when the tab is selected.
  void _onLoaded(TabLoaded tab, bool selected) {
    final before = _seen;
    if (identical(tab, before) && selected == _selected) return;
    _seen = tab;
    _selected = selected;
    if (before == null ||
        tab.refreshing ||
        tab.pagesLoaded < before.pagesLoaded) {
      _idle = 0;
    } else if (tab.pagesLoaded > before.pagesLoaded) {
      _idle = _height(tab) > _height(before) ? 0 : _idle + 1;
    }
    if (tab.next == null ||
        tab.refreshing ||
        tab.refreshFailure != null ||
        tab.paging is! PagingIdle) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final tail = _tail.currentContext;
      if (tail == null) return;
      final position = Scrollable.of(tail).position;
      if (position.hasContentDimensions) _onMetrics(position);
    });
  }

  /// What makes the tab taller, in titles and rows: a `list` shows only its
  /// first rows and a shelf grows sideways.
  int _height(TabLoaded tab) => switch (tab.content) {
    TabFlat(:final cards) => cards.length,
    TabSections(:final sections) => sections.fold(
      0,
      (n, s) =>
          n +
          1 +
          switch (s.layout) {
            SectionLayout.top => s.cards.length,
            SectionLayout.list => math.min(s.cards.length, browseListRows),
            SectionLayout.shelf => 0,
          },
    ),
  };

  /// The user scrolled or asked: the tab may page by itself again.
  void _resume() {
    if (_idle > 0) setState(() => _idle = 0);
  }

  void _loadMore() {
    _resume();
    _controller.loadMore(widget.index);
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
    final selected = ref.watch(
      sourcePageProvider(widget.pageKey)
          .select((s) => s is SourcePageReady && s.selected == widget.index),
    );
    // Keeps the playing mark alive for cards that no row listens for.
    ref.watch(playedIdsProvider(_listKey));
    if (entry == null) return const SizedBox.shrink();
    final state = entry.state;
    _queue = state is TabLoaded ? browseQueueCards(state) : const [];
    if (state is TabLoaded) _onLoaded(state, selected);
    final l10n = AppLocalizations.of(context);
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n is UserScrollNotification &&
            n.metrics.axis == Axis.vertical &&
            n.direction != ScrollDirection.idle) {
          _resume();
        }
        return _onMetrics(n.metrics);
      },
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) => _onMetrics(n.metrics),
        child: CustomScrollView(
          key: PageStorageKey('online-tab-${widget.index}-${entry.title}'),
          slivers: [
            if (widget.index == 0 && entry.state is TabLoaded)
              SliverToBoxAdapter(
                child: InfoSourceNote(
                  installId: widget.pageKey.installId,
                  sourceName: widget.sourceName,
                ),
              ),
            ..._slivers(context, l10n, entry),
            SliverToBoxAdapter(child: SizedBox.shrink(key: _tail)),
          ],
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
    final tabTitle = entry.title ?? l10n.onlineDiscoverTab;
    switch (entry.state) {
      case TabIdle() || TabLoading():
        return const [SliverToBoxAdapter(child: ResultsSkeleton())];
      case TabFailed(:final failure, :final retryAt, :final span):
        return tabFailedSlivers(
          context,
          failure: failure,
          retryAt: retryAt,
          span: span,
          tabTitle: tabTitle,
          installId: installId,
          sourceName: widget.sourceName,
          onRetry: _retry,
        );
      case final TabLoaded loaded:
        return tabBodySlivers(
          context,
          loaded,
          listKey: _listKey,
          page: null,
          installId: installId,
          sourceName: widget.sourceName,
          title: tabTitle,
          emptyMessage: l10n.onlineTabEmpty,
          onPlay: _play,
          onPlayAll: () => _playAt(null),
          onShuffle: _shuffle,
          onRetry: _retry,
          onLoadMore: _stalled ? _loadMore : null,
          onSeeAll: sectionOpener(
            context,
            installId,
            (section) => TabSeeAll(widget.index, section),
          ),
          lazy: LazyCallbacks(
            onNeeded: (i) => _controller.requestLazy(widget.index, i),
            onGone: (i) => _controller.dropLazy(widget.index, i),
            onRetry: _retryLazy,
          ),
        );
    }
  }
}
