import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../ai/state/store_skill_filter.dart';

/// Lọc of the skill store: Trạng thái, Công cụ, Tác giả, Repository.
class SkillStoreFilterBody extends ConsumerWidget {
  const SkillStoreFilterBody({super.key, required this.raised});

  final bool raised;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final filter = ref.watch(storeSkillFilterProvider);
    void edit(StoreSkillFilter Function(StoreSkillFilter) change) => ref
        .read(storeSkillFilterProvider.notifier)
        .set(change(ref.read(storeSkillFilterProvider)));
    final authors = ref.watch(storeSkillAuthorsProvider);
    final repos = ref.watch(storeSkillReposProvider);
    final shown = ref.watch(storeSkillViewProvider).value?.shownCount ?? 0;

    return KStoreFilterBody(
      raised: raised,
      title: l10n.pluginsFilterTitle,
      showingLabel: l10n.aiSetStoreShowing(shown),
      resetLabel: l10n.skinsFilterReset,
      doneLabel: l10n.pluginsFilterDone,
      onReset: filter.differsFromDefault
          ? () => edit((f) => f.withoutValues)
          : null,
      groups: [
        KStoreFilterGroup(
          title: l10n.pluginsFilterGroupState,
          chips: [
            for (final chip in SkillStateChip.values)
              KStoreFilterChip(
                label: switch (chip) {
                  SkillStateChip.installed => l10n.pluginsStateInstalled,
                  SkillStateChip.notInstalled => l10n.pluginsStateNotInstalled,
                  SkillStateChip.updatable => l10n.pluginsStateUpdatable,
                },
                selected: filter.states.contains(chip),
                onTap: () => edit((f) => f.toggleState(chip)),
              ),
          ],
        ),
        KStoreFilterGroup(
          title: l10n.aiSetStoreFilterTools,
          chips: [
            for (final chip in SkillRiskChip.values)
              KStoreFilterChip(
                label: switch (chip) {
                  SkillRiskChip.read => l10n.aiSetSkillToolRead,
                  SkillRiskChip.write => l10n.aiSetSkillToolWrite,
                },
                selected: filter.risks.contains(chip),
                onTap: () => edit((f) => f.toggleRisk(chip)),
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
}
