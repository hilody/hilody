import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/browse/browse_key.dart';
import '../../state/browse/source_page_controller.dart';
import '../../state/browse/source_page_state.dart';
import '../../state/browse/tab_state.dart';
import 'source_tab_bar.dart' show selectedTabOf;
import 'tab_page.dart';

/// One page per tab. The selection lives in the controller: a bar tap or key
/// selects first, then this pager moves to the page (one jump, or one
/// animation whose passing pages are ignored); a swipe selects when the page
/// has come to rest. Desktop never swipes.
class SourceTabPager extends ConsumerStatefulWidget {
  const SourceTabPager({
    super.key,
    required this.pageKey,
    required this.sourceName,
    required this.tabCount,
    this.position,
  });

  final BrowseKey pageKey;
  final String sourceName;
  final int tabCount;

  /// Written with the pager's fractional page on every scroll frame, for the
  /// tab bar's underline. Only listeners of it repaint.
  final ValueNotifier<double>? position;

  @override
  ConsumerState<SourceTabPager> createState() => _SourceTabPagerState();
}

class _SourceTabPagerState extends ConsumerState<SourceTabPager> {
  late final PageController _pages;
  int _move = 0;
  bool _moving = false;

  SourcePageController get _controller =>
      ref.read(sourcePageProvider(widget.pageKey).notifier);

  @override
  void initState() {
    super.initState();
    final selected = selectedTabOf(
      ref.read(sourcePageProvider(widget.pageKey)),
    );
    _pages = PageController(initialPage: selected)..addListener(_publish);
  }

  void _publish() {
    final position = widget.position;
    if (position == null || !_pages.hasClients) return;
    final metrics = _pages.position;
    if (!metrics.haveDimensions) return;
    position.value = _pages.page ?? position.value;
  }

  @override
  void dispose() {
    _pages.removeListener(_publish);
    _pages.dispose();
    super.dispose();
  }

  Future<void> _goTo(int i) async {
    if (!_pages.hasClients || _pages.page?.round() == i) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(i);
      return;
    }
    final mine = ++_move;
    _moving = true;
    try {
      await _pages.animateToPage(
        i,
        duration: KMotion.normal,
        curve: KMotion.slide,
      );
    } finally {
      if (mine == _move) _moving = false;
    }
  }

  /// A drag came to rest on another page: that page is now selected.
  bool _onScrollEnd(ScrollEndNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.horizontal || _moving) {
      return false;
    }
    final page = _pages.page?.round();
    if (page != null &&
        page != selectedTabOf(ref.read(sourcePageProvider(widget.pageKey)))) {
      _controller.select(page);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      sourcePageProvider(widget.pageKey).select(selectedTabOf),
      (_, next) => _goTo(next),
    );
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    return NotificationListener<ScrollEndNotification>(
      onNotification: _onScrollEnd,
      child: PageView.builder(
        controller: _pages,
        itemCount: widget.tabCount,
        physics: desktop ? const NeverScrollableScrollPhysics() : null,
        itemBuilder: (_, i) => _KeptTab(
          pageKey: widget.pageKey,
          index: i,
          sourceName: widget.sourceName,
        ),
      ),
    );
  }
}

/// A tab body with pull-to-refresh that stays built once it has content, so
/// leaving it and coming back costs nothing. A tab still loading is let go.
class _KeptTab extends ConsumerStatefulWidget {
  const _KeptTab({
    required this.pageKey,
    required this.index,
    required this.sourceName,
  });

  final BrowseKey pageKey;
  final int index;
  final String sourceName;

  @override
  ConsumerState<_KeptTab> createState() => _KeptTabState();
}

class _KeptTabState extends ConsumerState<_KeptTab>
    with AutomaticKeepAliveClientMixin {
  bool _loaded = false;

  bool _isLoaded(SourcePageState s) =>
      s is SourcePageReady &&
      widget.index < s.tabs.length &&
      s.tabs[widget.index].state is TabLoaded;

  @override
  bool get wantKeepAlive => _loaded;

  @override
  void initState() {
    super.initState();
    _loaded = _isLoaded(ref.read(sourcePageProvider(widget.pageKey)));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen(sourcePageProvider(widget.pageKey).select(_isLoaded), (_, now) {
      _loaded = now;
      updateKeepAlive();
    });
    return RefreshIndicator(
      onRefresh: ref.read(sourcePageProvider(widget.pageKey).notifier).refresh,
      child: TabPage(
        pageKey: widget.pageKey,
        index: widget.index,
        sourceName: widget.sourceName,
      ),
    );
  }
}
