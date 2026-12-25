import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../plugins/domain/catalog/suggested_repo.dart';
import '../plugins/repos/add_repository_dialog.dart';
import '../plugins/repos/repo_suggestions.dart';

/// A store no repository fills: icon, [title], [body], [Thêm repository] and
/// under it the suggested repositories.
class StoreNoRepositoryBlock extends StatelessWidget {
  const StoreNoRepositoryBlock({
    super.key,
    required this.title,
    required this.body,
    this.suggestions = const [],
  });

  final String title;
  final String body;
  final List<SuggestedRepo> suggestions;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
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
              title,
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
          ),
          const KGap(KSpace.x2),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: KLayout.dialog),
              child: Text(
                body,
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
