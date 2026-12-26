import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/install/install_result.dart';
import '../../../plugins/domain/install/prepare_result.dart';
import '../../../plugins/state/install_ops.dart';
import 'update_failures.dart';
import 'update_reasons.dart';

/// [Cập nhật] of a row: updates in place. The row shows the progress, a
/// failure puts the red line on the row and the same sentence in a SnackBar, a
/// new version that adds hosts turns the row into [Xem]. Returns what the
/// update said, for a page that shows more than the row does.
Future<InstallResult> updatePlugin(
  BuildContext context,
  InstallOps ops,
  UpdateFailures failures, {
  required String installId,
  required String name,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = AppLocalizations.of(context);
  failures.clear(installId);
  final run = await ops.update(installId);
  final result = run.result;
  if (result is Installed) {
    final version = run.version;
    showAppSnackBarOn(
      messenger,
      version == null
          ? l10n.pluginsUpdatedNoVersion(name)
          : l10n.pluginsPkgUpdated(name, version),
    );
  } else if (needsReviewResult(result)) {
    showAppSnackBarOn(messenger, l10n.pluginsUpdateNeedsReview(name));
  } else {
    final line = _recordFailure(failures, l10n, installId, result);
    if (line != null) showAppSnackBarOn(messenger, line);
  }
  return result;
}

/// "Cập nhật tất cả": runs the update of every plugin without new hosts, then
/// says how it went. A version that adds hosts is never installed here.
Future<void> updateAllPlugins(BuildContext context, InstallOps ops) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = AppLocalizations.of(context);
  // Taken before the wait: each row is written as its item ends, also when the
  // page is gone by then.
  final failures = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(updateFailuresProvider.notifier);
  final state = await ops.updateAll(
    onStart: failures.clear,
    onDone: (id, result) {
      if (!_alreadyNewest(result)) _recordFailure(failures, l10n, id, result);
    },
  );
  var updated = 0;
  var review = 0;
  var failed = 0;
  for (final outcome in state.outcomes) {
    final result = outcome.result;
    if (result is Installed) {
      updated++;
    } else if (needsReviewResult(result)) {
      review++;
    } else if (!_cancelled(result) && !_alreadyNewest(result)) {
      failed++;
    }
  }
  final parts = [
    if (updated > 0) l10n.pluginsUpdateAllUpdated(updated),
    if (review > 0) l10n.pluginsUpdateAllReview(review),
    if (failed > 0) l10n.pluginsUpdateAllFailed(failed),
    if (state.stopped)
      l10n.pluginsUpdateFailedLine(l10n.pluginsUpdateReasonOther),
  ];
  if (parts.isEmpty) return;
  showAppSnackBarOn(messenger, parts.join(' · '));
}

bool _cancelled(InstallResult result) =>
    result is InstallPrepareFailed && result.failure is PrepareCancelled;

/// Updated on its own before "Cập nhật tất cả" reached it: nothing to do.
bool _alreadyNewest(InstallResult result) =>
    result is InstallRefused && result.failure == InstallFailure.noNewerVersion;

/// Puts the red line on the row of a real failure and returns it; null for a
/// write, a review wait or a cancel.
String? _recordFailure(
  UpdateFailures failures,
  AppLocalizations l10n,
  String installId,
  InstallResult result,
) {
  if (result is Installed || needsReviewResult(result) || _cancelled(result)) {
    return null;
  }
  final line = l10n.pluginsUpdateFailedLine(updateReason(l10n, result));
  failures.set(installId, line);
  return line;
}
