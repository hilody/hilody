import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../ai/domain/skills/store_skill.dart';
import '../../../ai/state/store_skill_ops.dart';
import '../../plugins/updates/update_failures.dart';
import '../skill_paths.dart';

final _log = Logger('ai.skills');

/// Stores the [pack] the user has read.
Future<void> installSkill(
  BuildContext context,
  StoreSkillOps ops,
  StoreSkillPack pack,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final l10n = AppLocalizations.of(context);
  final result = await ops.install(pack);
  showAppSnackBarOn(
    messenger,
    result is StoreSkillDone
        ? l10n.aiSetStoreInstalled(pack.name)
        : l10n.aiSetStoreInstallFailed(pack.name),
  );
}

/// Updates the installed skill [installId]. A new version the user has to see
/// opens its page, unless the page that asked is no longer on top: the update
/// is then still offered.
Future<StoreSkillResult> updateSkill(
  BuildContext context,
  StoreSkillOps ops, {
  required String installId,
  required String name,
}) async {
  final report = _updateReport(context, installId: installId, name: name);
  final result = await ops.update(installId);
  report(result);
  if (result is StoreSkillNeedsReview &&
      context.mounted &&
      (ModalRoute.of(context)?.isCurrent ?? false)) {
    unawaited(context.push(SkillPaths.page(installId), extra: result));
  }
  return result;
}

/// Stores the new version the user has just read.
Future<StoreSkillResult> applyReviewedSkill(
  BuildContext context,
  StoreSkillOps ops,
  StoreSkillNeedsReview review, {
  required String installId,
}) async {
  final report = _updateReport(
    context,
    installId: installId,
    name: review.pack.name,
  );
  final result = await ops.applyReviewed(review);
  report(result);
  return result;
}

/// "Cập nhật tất cả": updates what can be updated without asking and says how
/// it went. A version the user has to see stays offered.
Future<void> updateAllSkills(BuildContext context, StoreSkillOps ops) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final l10n = AppLocalizations.of(context);
  final failures = _failuresOf(context);
  final List<(String, StoreSkillResult)> results;
  try {
    results = await ops.updateAll();
  } on Object catch (error) {
    _log.warning('Updating every skill failed: ${error.runtimeType}');
    showAppSnackBarOn(messenger, l10n.aiSetStoreListFailed);
    return;
  }
  var updated = 0;
  var review = 0;
  var failed = 0;
  for (final (installId, result) in results) {
    failures.clear(installId);
    switch (result) {
      case StoreSkillDone():
        updated++;
      case StoreSkillNeedsReview():
        review++;
      case StoreSkillFailed(:final problem):
        final reason = _reason(l10n, problem);
        if (reason == null) continue;
        failures.set(installId, l10n.pluginsUpdateFailedLine(reason));
        failed++;
    }
  }
  final parts = [
    if (updated > 0)
      review == 0 && failed == 0
          ? l10n.aiSetStoreAllDoneAlone(updated)
          : l10n.aiSetStoreAllDone(updated),
    if (review > 0) l10n.aiSetStoreAllReview(review),
    if (failed > 0) l10n.aiSetStoreAllFailed(failed),
  ];
  if (parts.isNotEmpty) showAppSnackBarOn(messenger, parts.join(' · '));
}

/// Asks, then removes; [onConfirmed] runs before anything is removed. False
/// when nothing was.
Future<bool> removeSkill(
  BuildContext context,
  StoreSkillOps ops, {
  required String installId,
  required String name,
  required VoidCallback onConfirmed,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final l10n = AppLocalizations.of(context);
  final confirmed = await confirmAction(
    context,
    title: l10n.aiSetStoreRemoveTitle(name),
    message: l10n.aiSetStoreRemoveBody,
    confirmLabel: l10n.aiSetStoreRemoveConfirm,
    destructive: true,
  );
  if (!confirmed) return false;
  onConfirmed();
  final removed = await ops.remove(installId);
  showAppSnackBarOn(
    messenger,
    removed ? l10n.aiSetStoreRemoved(name) : l10n.aiSetStoreRemoveFailed(name),
  );
  return removed;
}

/// Says how an update of [installId] ended. Everything is taken now: the page
/// may be gone by then.
void Function(StoreSkillResult) _updateReport(
  BuildContext context, {
  required String installId,
  required String name,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final l10n = AppLocalizations.of(context);
  final failures = _failuresOf(context)..clear(installId);
  return (result) {
    switch (result) {
      case StoreSkillDone():
        showAppSnackBarOn(messenger, l10n.aiSetStoreUpdated(name));
      case StoreSkillNeedsReview():
        break;
      case StoreSkillFailed(:final problem):
        final reason = _reason(l10n, problem);
        if (reason != null) {
          failures.set(installId, l10n.pluginsUpdateFailedLine(reason));
          showAppSnackBarOn(
            messenger,
            l10n.aiSetStoreUpdateFailed(name, reason),
          );
        } else {
          showAppSnackBarOn(
            messenger,
            problem == StoreSkillProblem.gone
                ? l10n.aiSetStoreGone(name)
                : l10n.aiSetStoreLatest(name),
          );
        }
    }
  };
}

UpdateFailures _failuresOf(BuildContext context) => ProviderScope.containerOf(
  context,
  listen: false,
).read(updateFailuresProvider.notifier);

/// Why an update failed; null when nothing is wrong with the skill's row.
String? _reason(AppLocalizations l10n, StoreSkillProblem problem) =>
    switch (problem) {
      StoreSkillProblem.network => l10n.pluginsLoadReasonNetwork,
      StoreSkillProblem.notFound ||
      StoreSkillProblem.refused ||
      StoreSkillProblem.changed => l10n.aiSetStoreReasonFile,
      StoreSkillProblem.unreadable ||
      StoreSkillProblem.needsNewerApp => l10n.aiSetStoreReasonUnusable,
      StoreSkillProblem.storage => l10n.pluginsLoadReasonStorage,
      StoreSkillProblem.gone || StoreSkillProblem.alreadyNewest => null,
    };
