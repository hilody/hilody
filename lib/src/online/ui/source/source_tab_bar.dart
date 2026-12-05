import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../state/browse/browse_key.dart';
import '../../state/browse/source_page_controller.dart';
import '../../state/browse/source_page_state.dart';
import '../../state/online_data_providers.dart';
import '../genre/online_genres_button.dart';

/// Titles of the tabs compared by value, so a tab loading does not rebuild
/// the bar. A null title (single page) stays null.
class TabTitles {
  const TabTitles(this.titles);
  final List<String?> titles;

  @override
  bool operator ==(Object other) =>
      other is TabTitles && listEquals(other.titles, titles);

  @override
  int get hashCode => Object.hashAll(titles);
}

TabTitles tabTitlesOf(SourcePageState s) => TabTitles([
  if (s is SourcePageReady)
    for (final t in s.tabs) t.title,
]);

int selectedTabOf(SourcePageState s) => s is SourcePageReady ? s.selected : 0;

/// The tab bar of a source with two or more tabs. A tap or a key only says
/// which tab; the pager follows the selection.
class SourceTabBar extends ConsumerWidget {
  const SourceTabBar({super.key, required this.pageKey, this.position});

  final BrowseKey pageKey;

  /// Fractional page index from the pager, so the underline follows a drag.
  final ValueListenable<double>? position;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final titles = ref
        .watch(sourcePageProvider(pageKey).select(tabTitlesOf))
        .titles;
    final selected = ref.watch(
      sourcePageProvider(pageKey).select(selectedTabOf),
    );
    // The Thể loại icon stands before the first tab, only for `genre.js`.
    final genre = ref.watch(
      onlineCapabilitiesProvider(pageKey.installId)
          .select((c) => c?.genre ?? false),
    );
    return KSecondaryTabBar(
      leading: genre ? OnlineGenresButton(installId: pageKey.installId) : null,
      labels: [for (final t in titles) t ?? l10n.onlineDiscoverTab],
      selectedIndex: selected,
      position: position,
      onSelected: ref.read(sourcePageProvider(pageKey).notifier).select,
      backTooltip: l10n.onlineTabsBackTooltip,
      backLabel: l10n.onlineTabsScrollBack,
      forwardTooltip: l10n.onlineTabsForwardTooltip,
      forwardLabel: l10n.onlineTabsScrollForward,
    );
  }
}
