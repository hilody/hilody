import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/state/store_ops.dart';
import '../../../plugins/state/store_view_models.dart';
import '../../../plugins/state/suggested_repos_provider.dart';
import '../../settings/ui/settings_scaffold.dart';
import '../../skills/skill_paths.dart';
import '../../skins/skin_paths.dart';
import '../plugin_paths.dart';
import 'add_repository_dialog.dart';
import 'remove_repository_dialog.dart';
import 'repo_suggestions.dart';
import 'repository_row.dart';

/// Repository: the repositories the user added, a refresh button in the
/// header and a floating button to add one. Shared by the three stores; [from]
/// says where ← returns. Below the list the suggested repositories that are
/// left to add.
/// The store that opened the repositories.
enum RepositoriesFrom { plugins, skins, skills }

class RepositoriesPage extends ConsumerWidget {
  const RepositoriesPage({super.key, this.from = RepositoriesFrom.plugins});

  final RepositoriesFrom from;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final repos = ref.watch(repoViewsProvider);
    final suggestions = ref.watch(repoSuggestionsProvider);
    final ops = ref.read(storeOpsProvider);
    // A refresh also loads the suggested list, so it is useful with no rows.
    final suggests = ref.watch(suggestedReposUrlProvider) != null;
    final gutter = KLayout.gutterOf(context);
    final rows = repos.value ?? const <RepoView>[];
    return Stack(
      children: [
        SettingsScaffold(
          title: l10n.pluginsReposTitle,
          parentPath: switch (from) {
            RepositoriesFrom.plugins => PluginPaths.store,
            RepositoriesFrom.skins => SkinPaths.store,
            RepositoriesFrom.skills => SkillPaths.home,
          },
          actions: [
            KIconButton(
              icon: KIcons.refresh,
              tooltip: l10n.pluginsReposRefreshAll,
              onPressed: rows.isEmpty && !suggests
                  ? null
                  : () => unawaited(ops.refreshAll()),
            ),
          ],
          children: [
            if (repos.hasError)
              KInlineNotice(
                icon: KIcons.warning,
                tone: KInlineNoticeTone.errorFilled,
                message: l10n.pluginsLoadFailed,
              )
            else
              SetupCard(
                children: [
                  if (rows.isEmpty && repos.hasValue)
                    Padding(
                      padding: const EdgeInsets.all(KSpace.x4),
                      child: Text(
                        l10n.pluginsReposEmpty,
                        style: Theme.of(context).textTheme.bodyMedium
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  for (final repo in rows)
                    RepositoryRow(
                      key: ValueKey(repo.id),
                      repo: repo,
                      onRetry: () => unawaited(ops.refresh(repo.id)),
                      onRemove: () => confirmRemoveRepository(context, repo),
                    ),
                ],
              ),
            if (suggestions.isNotEmpty) RepoSuggestions(repos: suggestions),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  KIcons.info,
                  size: KIconSize.xs,
                  color: scheme.onSurfaceVariant,
                ),
                const KGap(KSpace.x2),
                Expanded(
                  child: Text(
                    switch (from) {
                      RepositoriesFrom.plugins => l10n.pluginsReposFooter,
                      RepositoriesFrom.skins => l10n.skinsReposFooter,
                      RepositoriesFrom.skills => l10n.aiSetStoreReposFooter,
                    },
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
            // The button floats over the list: this keeps the last row clear.
            const SizedBox(height: KFab.listEndPadding - KSpace.x7),
          ],
        ),
        // Bottom end of the page column, not of the window: the column is
        // centred and at most KLayout.settings wide.
        Positioned.fill(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: KLayout.settings),
              child: Padding(
                padding: EdgeInsetsDirectional.only(
                  end: gutter,
                  bottom: MediaQuery.paddingOf(context).bottom + KSpace.x4,
                ),
                child: Align(
                  alignment: AlignmentDirectional.bottomEnd,
                  child: KFab(
                    icon: KIcons.add,
                    tooltip: l10n.pluginsAddRepository,
                    onPressed: () => showAddRepositoryDialog(context),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
