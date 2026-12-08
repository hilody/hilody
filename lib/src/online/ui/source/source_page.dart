import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart' show FormFactor;
import 'package:material_ui/material_ui.dart';

import '../../../library/ui/browse/library_list_scaffold.dart'
    show libraryGutter;
import '../../state/browse/browse_key.dart';
import '../../state/browse/source_page_controller.dart';
import '../../state/browse/source_page_state.dart';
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

class _Tabs extends ConsumerStatefulWidget {
  const _Tabs({required this.pageKey, required this.sourceName});

  final BrowseKey pageKey;
  final String sourceName;

  @override
  ConsumerState<_Tabs> createState() => _TabsState();
}

class _TabsState extends ConsumerState<_Tabs> {
  /// Fractional page index shared by the pager (writer) and the bar.
  late final ValueNotifier<double> _position = ValueNotifier(
    selectedTabOf(ref.read(sourcePageProvider(widget.pageKey))).toDouble(),
  );

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pageKey = widget.pageKey;
    final provider = sourcePageProvider(pageKey);
    final count = ref.watch(
      provider.select((s) => s is SourcePageReady ? s.tabs.length : 0),
    );
    return Column(
      children: [
        if (count >= 2)
          // Desktop: the line and the edge fades stop at the gutters.
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: FormFactor.of(context) == FormFactor.desktop
                  ? libraryGutter(context)
                  : 0,
            ),
            child: SourceTabBar(pageKey: pageKey, position: _position),
          ),
        Expanded(
          child: SourceTabPager(
            pageKey: pageKey,
            sourceName: widget.sourceName,
            tabCount: count,
            position: _position,
          ),
        ),
      ],
    );
  }
}
