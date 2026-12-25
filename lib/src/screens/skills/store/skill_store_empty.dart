import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/state/store_ops.dart';
import '../../store_frame/store_empty_block.dart';
import '../../store_frame/store_note_footer.dart';

/// No repository lists a skill. Its title differs when there are repositories.
class SkillNoRepositoryCard extends ConsumerWidget {
  const SkillNoRepositoryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final added = ref.watch(repoViewsProvider).value?.isNotEmpty ?? false;
    return StoreNoRepositoryBlock(
      title: added ? l10n.aiSetStoreNoRepoWithSkills : l10n.pluginsNoRepoTitle,
      body: l10n.aiSetStoreNoRepoBody,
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
