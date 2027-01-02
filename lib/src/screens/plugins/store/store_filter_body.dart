import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/state/chat_plugins_usable_provider.dart';
import '../../../plugins/state/web_plugins_usable_provider.dart';
import '../../../plugins/state/store_filter.dart';
import '../../../plugins/state/store_ops.dart';
import '../../../plugins/state/store_view_provider.dart';
import '../common/plugin_labels.dart';
import 'store_filter_toggles.dart';

/// Content of the plugin store Lọc sheet / panel. Every tap filters the list at
/// once; the footer says how many plugins show.
class StoreFilterBody extends ConsumerWidget {
  const StoreFilterBody({super.key, required this.raised});

  /// The body sits on a raised surface (the desktop panel), so unselected
  /// chips stand out from it.
  final bool raised;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final filter = ref.watch(storeFilterProvider);
    // Each tap edits the filter as it is now, not as it was when this built.
    void edit(StoreFilter Function(StoreFilter) change) => ref
        .read(storeFilterProvider.notifier)
        .set(change(ref.read(storeFilterProvider)));
    final chat = ref.watch(chatPluginsUsableProvider);
    final web = ref.watch(webPluginsUsableProvider);
    final facets = ref.watch(storeFacetsProvider);
    final repos = ref.watch(pluginStoreFilterReposProvider);
    final shown = ref.watch(storeViewProvider).value?.shownCount ?? 0;
    final languages = [
      ...facets.languages,
    ]..sort((a, b) => languageLabel(l10n, a).compareTo(languageLabel(l10n, b)));

    return KStoreFilterBody(
      raised: raised,
      title: l10n.pluginsFilterTitle,
      showingLabel: l10n.pluginsFilterShowing(shown),
      resetLabel: l10n.pluginsFilterClearAll,
      doneLabel: l10n.pluginsFilterDone,
      onReset: filter.differsFromDefault
          ? () => edit((f) => f.withoutValues)
          : null,
      groups: [
        KStoreFilterGroup(
          title: l10n.pluginsFilterGroupKind,
          chips: [
            KStoreFilterChip(
              label: l10n.pluginsFilterKindAll,
              selected: filter.allKindsSelected,
              onTap: () => edit((f) => f.selectAllKinds()),
            ),
            for (final g in StoreKindGroup.values)
              if ((chat || g != StoreKindGroup.aiChat) &&
                  (web || g != StoreKindGroup.web))
                KStoreFilterChip(
                  label: kindGroupLabel(l10n, g),
                  selected: filter.hasKind(g),
                  onTap: () => edit((f) => f.toggleKind(g)),
                  tooltip: kindGroupHelp(l10n, g),
                ),
          ],
        ),
        KStoreFilterGroup(
          title: l10n.pluginsFilterGroupState,
          chips: [
            for (final s in StoreStateChip.values)
              KStoreFilterChip(
                label: _stateLabel(l10n, s),
                selected: filter.hasState(s),
                onTap: () => edit((f) => f.toggleState(s)),
              ),
          ],
        ),
        KStoreFilterGroup(
          title: l10n.pluginsFilterGroupLanguage,
          chips: [
            for (final key in languages)
              KStoreFilterChip(
                label: languageLabel(l10n, key),
                selected: filter.languages.contains(key),
                onTap: () => edit((f) => f.toggleLanguage(key)),
              ),
          ],
        ),
        KStoreFilterGroup(
          title: l10n.pluginsFilterGroupAuthor,
          chips: [
            for (final author in facets.authors)
              KStoreFilterChip(
                label: author,
                selected: filter.authors.contains(author),
                onTap: () => edit((f) => f.toggleAuthor(author)),
              ),
          ],
        ),
        KStoreFilterGroup(
          title: l10n.pluginsFilterGroupRepository,
          chips: [
            for (final repo in repos)
              KStoreFilterChip(
                label: repo.name,
                selected: filter.repoIds.contains(repo.id),
                onTap: () => edit((f) => f.toggleRepo(repo.id)),
              ),
          ],
        ),
      ],
    );
  }

  static String _stateLabel(AppLocalizations l10n, StoreStateChip chip) =>
      switch (chip) {
        StoreStateChip.installed => l10n.pluginsStateInstalled,
        StoreStateChip.notInstalled => l10n.pluginsStateNotInstalled,
        StoreStateChip.updatable => l10n.pluginsStateUpdatable,
      };
}
