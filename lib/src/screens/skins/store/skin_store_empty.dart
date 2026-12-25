import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/catalog/suggested_repo.dart';
import '../../../plugins/state/store_ops.dart';
import '../../../plugins/state/suggested_repos_provider.dart';
import '../../plugins/repos/add_repository_dialog.dart';
import '../../plugins/repos/repo_suggestions.dart';

/// Empty-repository block of the skin store: icon, "Chưa có repository nào"
/// (another title when there are repositories, none with skins), explanation,
/// [Thêm repository], and below the button the suggested repositories that
/// hold skins. Installed skins remain listed below it.
class SkinNoRepositoryCard extends ConsumerWidget {
  const SkinNoRepositoryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final added = ref.watch(repoViewsProvider).value?.isNotEmpty ?? false;
    final suggestions = [
      for (final repo in ref.watch(repoSuggestionsProvider))
        if (repo.kinds.contains(SuggestedRepoKind.skin)) repo,
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: KSpace.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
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
              added ? l10n.skinsNoRepoWithSkins : l10n.pluginsNoRepoTitle,
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
          ),
          const KGap(KSpace.x2),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: KLayout.dialog),
              child: Text(
                suggestions.isEmpty
                    ? l10n.skinsNoRepoBodyAlone
                    : l10n.skinsNoRepoBody,
                style: text.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
          const KGap(KSpace.x4),
          Center(
            child: FilledButton.icon(
              onPressed: () => showAddRepositoryDialog(context),
              icon: const Icon(KIcons.add),
              label: Text(l10n.pluginsAddRepository),
            ),
          ),
          if (suggestions.isNotEmpty) ...[
            const KGap(KSpace.x4),
            RepoSuggestions(repos: suggestions),
          ],
        ],
      ),
    );
  }
}

/// Footer at the bottom of the skin store: optional "N skin cần Hilody mới
/// hơn" count and the data-only explanation sentence.
class SkinStoreFooter extends StatelessWidget {
  const SkinStoreFooter({super.key, required this.newerAppCount});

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
            l10n.skinsFooterNewer(newerAppCount),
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
            Expanded(child: Text(l10n.skinsFooterNote, style: style)),
          ],
        ),
      ],
    );
  }
}
