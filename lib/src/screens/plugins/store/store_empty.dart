import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/catalog/suggested_repo.dart';
import '../../../plugins/state/store_ops.dart';
import '../../../plugins/state/suggested_repos_provider.dart';
import '../repos/add_repository_dialog.dart';
import '../repos/repo_suggestions.dart';
import 'store_actions.dart';

/// "Chưa có repository nào": what a repository is and the three steps to add
/// one, with [Thêm repository] and [Cài từ tệp…]; under it the suggested
/// repositories that hold plugins. Its title differs when there are
/// repositories, none of them with plugins.
class NoRepositoryCard extends ConsumerWidget {
  const NoRepositoryCard({super.key, required this.actions});

  final StoreActions actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final added = ref.watch(repoViewsProvider).value?.isNotEmpty ?? false;
    final suggestions = [
      for (final repo in ref.watch(repoSuggestionsProvider))
        if (repo.kinds.contains(SuggestedRepoKind.plugin)) repo,
    ];
    final steps = [
      l10n.pluginsNoRepoStep1,
      l10n.pluginsNoRepoStep2,
      l10n.pluginsNoRepoStep3,
    ];
    final card = Material(
      color: scheme.surfaceContainerLow,
      shape: KShape.of(KRadius.lg),
      child: Padding(
        padding: const EdgeInsets.all(KSpace.x6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Icon(
                KIcons.repository,
                size: KIconSize.hero,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const KGap(KSpace.x3),
            Center(
              child: Text(
                added ? l10n.pluginsNoRepoWithPlugins : l10n.pluginsNoRepoTitle,
                style: text.titleMedium,
                textAlign: TextAlign.center,
              ),
            ),
            const KGap(KSpace.x2),
            Text(
              l10n.pluginsNoRepoBody,
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const KGap(KSpace.x4),
            for (var i = 0; i < steps.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: KSpace.x2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: KSpace.x6,
                      child: Text('${i + 1}.', style: text.bodyMedium),
                    ),
                    Expanded(child: Text(steps[i], style: text.bodyMedium)),
                  ],
                ),
              ),
            const KGap(KSpace.x3),
            Wrap(
              spacing: KSpace.x2,
              runSpacing: KSpace.x2,
              children: [
                FilledButton.icon(
                  onPressed: () => showAddRepositoryDialog(context),
                  icon: const Icon(KIcons.add),
                  label: Text(l10n.pluginsAddRepository),
                ),
                OutlinedButton(
                  onPressed: actions.onInstallFromFile == null
                      ? null
                      : () => actions.onInstallFromFile!(context),
                  child: Text(l10n.pluginsMenuInstallFile),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        card,
        if (suggestions.isNotEmpty) ...[
          const KGap(KSpace.x5),
          RepoSuggestions(repos: suggestions),
        ],
      ],
    );
  }
}

/// "n plugin cần Hilody mới hơn" and the sandbox sentence.
class StoreFooter extends StatelessWidget {
  const StoreFooter({super.key, required this.newerAppCount});

  final int newerAppCount;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: scheme.onSurfaceVariant);
    return Column(
      children: [
        if (newerAppCount > 0) ...[
          Text(
            l10n.pluginsFooterNewer(newerAppCount),
            style: style,
            textAlign: TextAlign.center,
          ),
          const KGap(KSpace.x3),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              KIcons.sandbox,
              size: KIconSize.xs,
              color: scheme.onSurfaceVariant,
            ),
            const KGap(KSpace.x2),
            Expanded(child: Text(l10n.pluginsSandboxNote, style: style)),
          ],
        ),
      ],
    );
  }
}
