import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/skins/skin_parts.dart';
import '../../../plugins/state/skins/skin_store_filter.dart';
import '../../../plugins/state/skins/skin_views_provider.dart';
import '../parts/skin_part_screen.dart';

/// Content of the skin store Lọc sheet (mobile) or 360 dp anchored panel
/// (desktop): Loại skin (only Thanh tua until Cover/App exist), Trạng thái,
/// Tác giả, Repository.
class SkinStoreFilterBody extends ConsumerWidget {
  const SkinStoreFilterBody({super.key, required this.raised});

  final bool raised;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final filter = ref.watch(skinStoreFilterProvider);
    void edit(SkinStoreFilter Function(SkinStoreFilter) change) => ref
        .read(skinStoreFilterProvider.notifier)
        .set(change(ref.read(skinStoreFilterProvider)));

    final authors = ref.watch(skinStoreFacetsProvider);
    final repos = ref.watch(skinStoreFilterReposProvider);
    final shown = ref.watch(skinStoreViewProvider).value?.shownCount ?? 0;

    return KStoreFilterBody(
      raised: raised,
      title: l10n.pluginsFilterTitle,
      showingLabel: l10n.skinsFilterShowing(shown),
      resetLabel: l10n.skinsFilterReset,
      doneLabel: l10n.pluginsFilterDone,
      onReset: filter.differsFromDefault
          ? () => edit((f) => f.withoutValues)
          : null,
      groups: [
        KStoreFilterGroup(
          title: l10n.skinsFilterGroupKind,
          chips: [
            for (final kind in SkinKindFilter.values)
              // A part the app cannot draw yet has no chip.
              if (isDrawableSkinPart(kind.part))
                KStoreFilterChip(
                  label: skinPartScreen(kind.part).kindLabel(l10n),
                  selected: filter.kinds.contains(kind),
                  onTap: () => edit((f) => f.toggleKind(kind)),
                ),
          ],
        ),
        KStoreFilterGroup(
          title: l10n.pluginsFilterGroupState,
          chips: [
            for (final state in SkinStateChip.values)
              KStoreFilterChip(
                label: _stateLabel(l10n, state),
                selected: filter.states.contains(state),
                onTap: () => edit((f) => f.toggleState(state)),
              ),
          ],
        ),
        KStoreFilterGroup(
          title: l10n.pluginsFilterGroupAuthor,
          chips: [
            for (final author in authors)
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

  static String _stateLabel(AppLocalizations l10n, SkinStateChip chip) =>
      switch (chip) {
        SkinStateChip.installed => l10n.skinsStateInstalled,
        SkinStateChip.notInstalled => l10n.skinsStateNotInstalled,
        SkinStateChip.updatable => l10n.skinsStateUpdatable,
      };
}
