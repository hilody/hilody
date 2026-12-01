import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/install/repo_results.dart';
import '../../../plugins/state/store_ops.dart';
import '../../../plugins/state/store_view_models.dart';

/// Asks "Gỡ {tên}?" and removes the repository on confirm. The plugins
/// installed from it stay. A failed removal is said in a snack bar.
Future<void> confirmRemoveRepository(
  BuildContext context,
  RepoView repo,
) async {
  final l10n = AppLocalizations.of(context);
  final ops = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(storeOpsProvider);
  final messenger = ScaffoldMessenger.of(context);
  final confirmed = await confirmAction(
    context,
    title: l10n.pluginsRemoveRepoTitle(repo.name),
    message: l10n.pluginsRemoveRepoBody,
    confirmLabel: l10n.pluginsRemoveRepoConfirm,
    destructive: true,
  );
  if (!confirmed) return;
  final result = await ops.remove(repo.id);
  if (result == RepoRemoveResult.failed) {
    showAppSnackBarOn(messenger, l10n.pluginsRemoveRepoFailed(repo.name));
  }
}
