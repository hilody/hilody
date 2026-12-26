import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/catalog/suggested_repo.dart';
import '../../../plugins/state/store_ops.dart';
import '../../../plugins/state/suggested_repos_provider.dart';
import '../../store_frame/store_empty_block.dart';
import '../../store_frame/store_note_footer.dart';

/// Empty-repository block of the skin store: icon, "Chưa có repository nào"
/// (another title when there are repositories, none with skins), explanation,
/// [Thêm repository], and below the button the suggested repositories that
/// hold skins. Installed skins remain listed below it.
class SkinNoRepositoryCard extends ConsumerWidget {
  const SkinNoRepositoryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final added = ref.watch(repoViewsProvider).value?.isNotEmpty ?? false;
    final suggestions = [
      for (final repo in ref.watch(repoSuggestionsProvider))
        if (repo.kinds.contains(SuggestedRepoKind.skin)) repo,
    ];
    return StoreNoRepositoryBlock(
      title: added ? l10n.skinsNoRepoWithSkins : l10n.pluginsNoRepoTitle,
      body: suggestions.isEmpty
          ? l10n.skinsNoRepoBodyAlone
          : l10n.skinsNoRepoBody,
      suggestions: suggestions,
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
    return StoreNoteFooter(
      newerLine: newerAppCount > 0
          ? l10n.skinsFooterNewer(newerAppCount)
          : null,
      note: l10n.skinsFooterNote,
    );
  }
}
