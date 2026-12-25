import 'package:flutter/widgets.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../foundation/format/time_of_day_text.dart';
import '../../plugins/state/store_view_models.dart';
import '../plugins/common/plugin_labels.dart';

/// Repository error or offline band placed above a store list: one repo failed
/// (its name, why, when the saved list is from), several failed, or every
/// repository failed for lack of a network. Renders nothing when all is well.
class StoreRepoBanner extends StatelessWidget {
  const StoreRepoBanner({
    super.key,
    required this.repos,
    required this.onRetryAll,
    required this.onRetryRepo,
  });

  final List<RepoView> repos;
  final VoidCallback onRetryAll;
  final void Function(int repoId) onRetryRepo;

  @override
  Widget build(BuildContext context) {
    final failed = [
      for (final repo in repos)
        if (repo.errorKind != null) repo,
    ];
    if (failed.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);

    // One failing repository is named; "offline" needs two or more, all down.
    final offline =
        repos.length >= 2 &&
        failed.length == repos.length &&
        failed.every((r) => isNetworkFailure(r.errorKind));
    if (offline) {
      return KInlineNotice(
        icon: KIcons.offlineNetwork,
        tone: KInlineNoticeTone.errorFilled,
        title: l10n.pluginsOfflineTitle,
        message: l10n.pluginsOfflineBody,
        actionLabel: l10n.pluginsRetry,
        onAction: onRetryAll,
      );
    }
    if (failed.length == 1) {
      final repo = failed.single;
      final at = repo.refreshedAt;
      return KInlineNotice(
        icon: KIcons.warning,
        tone: KInlineNoticeTone.errorFilled,
        title: l10n.pluginsRepoFailedOne(
          repo.name,
          repoLoadReason(l10n, repo.errorKind),
        ),
        message: at == null
            ? ''
            : l10n.pluginsRepoShowingSaved(
                timeOfDayText(DateTime.fromMillisecondsSinceEpoch(at)),
              ),
        actionLabel: l10n.pluginsRetry,
        onAction: () => onRetryRepo(repo.id),
      );
    }
    return KInlineNotice(
      icon: KIcons.warning,
      tone: KInlineNoticeTone.errorFilled,
      title: l10n.pluginsRepoFailedMany(failed.length),
      message: '',
      actionLabel: l10n.pluginsRetry,
      onAction: onRetryAll,
    );
  }
}
