import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/browse/browse_key.dart';
import '../../state/browse/source_page_controller.dart';
import '../../state/browse/source_page_state.dart';
import '../states/online_failure_view.dart';
import 'refresh_keys.dart';
import 'source_page_states.dart';
import 'source_tab_bar.dart';
import 'source_tab_pager.dart';

/// The body of a source under the root header: the tab bar (two tabs or
/// more) over one page per tab, or the plugin-wide state that replaces them.
class SourcePage extends ConsumerWidget {
  const SourcePage({
    super.key,
    required this.pageKey,
    required this.sourceName,
  });

  final BrowseKey pageKey;
  final String sourceName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(sourcePageProvider(pageKey).notifier);
    // Anything but a ready page is shown as it is; a ready one is null.
    final replaced = ref.watch(
      sourcePageProvider(pageKey)
          .select((s) => s is SourcePageReady ? null : s),
    );
    return RefreshKeys(
      onRefresh: controller.refresh,
      child: replaced != null
          ? SourcePageStateView(
              pageKey: pageKey,
              sourceName: sourceName,
              state: replaced,
            )
          : _Tabs(pageKey: pageKey, sourceName: sourceName),
    );
  }
}

class _Tabs extends ConsumerWidget {
  const _Tabs({required this.pageKey, required this.sourceName});

  final BrowseKey pageKey;
  final String sourceName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = sourcePageProvider(pageKey);
    final count = ref.watch(
      provider.select((s) => s is SourcePageReady ? s.tabs.length : 0),
    );
    final offline = ref.watch(provider.select(selectedTabOffline));
    return Column(
      children: [
        if (count >= 2) SourceTabBar(pageKey: pageKey),
        Expanded(
          // The pager stays built under the offline view, so the tabs keep
          // their place and a tap on another tab still works.
          child: Stack(
            children: [
              Positioned.fill(
                child: Offstage(
                  offstage: offline,
                  child: SourceTabPager(
                    pageKey: pageKey,
                    sourceName: sourceName,
                    tabCount: count,
                  ),
                ),
              ),
              if (offline)
                Positioned.fill(
                  child: OnlineFailureView.offline(
                    onRetry: ref.read(provider.notifier).retry,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
