import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/catalog/suggested_repo.dart';
import '../../../plugins/state/store_ops.dart';
import '../../../plugins/state/suggested_repos_provider.dart';
import '../../store_frame/store_empty_block.dart';
import '../../store_frame/store_note_footer.dart';

/// No repository lists a skill. Its title differs when there are repositories.
/// The suggested repositories that hold skills stand under the button.
class SkillNoRepositoryCard extends ConsumerWidget {
  const SkillNoRepositoryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final added = ref.watch(repoViewsProvider).value?.isNotEmpty ?? false;
    final suggestions = [
      for (final repo in ref.watch(repoSuggestionsProvider))
        if (repo.kinds.contains(SuggestedRepoKind.skill)) repo,
    ];
    return StoreNoRepositoryBlock(
      title: added ? l10n.aiSetStoreNoRepoWithSkills : l10n.pluginsNoRepoTitle,
      body: suggestions.isEmpty
          ? l10n.aiSetStoreNoRepoBody
          : l10n.aiSetStoreNoRepoBodySuggest,
      suggestions: suggestions,
    );
  }
}

/// "n skill cần Hilody mới hơn" and what a skill may do.
class SkillStoreFooter extends StatelessWidget {
  const SkillStoreFooter({super.key, required this.newerAppCount});

  final int newerAppCount;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return StoreNoteFooter(
      newerLine: newerAppCount > 0 ? l10n.aiSetStoreNewer(newerAppCount) : null,
      note: l10n.aiSetStoreNote,
    );
  }
}
