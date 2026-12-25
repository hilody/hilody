import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/browse/browse_key.dart';
import '../../state/browse/source_page_controller.dart';
import '../../state/browse/source_page_state.dart';
import '../../state/browse/tab_state.dart';
import 'source_tab_bar.dart' show selectedTabOf;
import 'tab_page.dart';

/// One page per tab, over [KTabPager]. The selection lives in the controller:
/// a bar tap or key selects first, a swipe selects when the page has come to
/// rest.
class SourceTabPager extends ConsumerWidget {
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

  /// Passed to [KTabPager.position].
  final ValueNotifier<double>? position;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return KTabPager(
      tabCount: tabCount,
      selectedIndex: ref.watch(
        sourcePageProvider(pageKey).select(selectedTabOf),
      ),
      onSettled: ref.read(sourcePageProvider(pageKey).notifier).select,
      position: position,
      itemBuilder: (_, i) =>
          _KeptTab(pageKey: pageKey, index: i, sourceName: sourceName),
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
