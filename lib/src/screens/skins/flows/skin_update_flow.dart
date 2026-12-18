import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/install/install_result.dart';
import '../../../plugins/domain/install/prepare_result.dart';
import '../../../plugins/domain/net/fetch_failure.dart';
import '../../../plugins/domain/skins/skin_install_result.dart';
import '../../../plugins/state/skins/skin_ops.dart';

/// Updates one installed repository skin in place and reports the outcome via
/// a SnackBar.
Future<SkinInstallResult> updateSkinInPlace(
  BuildContext context,
  SkinOps ops, {
  required String installId,
  required String name,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = AppLocalizations.of(context);
  final result = await ops.update(installId);
  if (result is SkinInstalled) {
    showAppSnackBarOn(messenger, l10n.skinsUpdated(name));
  } else {
    showAppSnackBarOn(
      messenger,
      l10n.skinsUpdateFailed(name, _failureReason(l10n, result)),
    );
  }
  return result;
}

/// Runs "Cập nhật tất cả" for skins and shows a summary SnackBar.
Future<void> updateAllSkins(BuildContext context, SkinOps ops) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = AppLocalizations.of(context);
  final state = await ops.updateAll();
  var updated = 0;
  var failed = 0;
  for (final outcome in state.outcomes) {
    if (outcome.result is SkinInstalled) {
      updated++;
    } else {
      failed++;
    }
  }
  final parts = [
    if (updated > 0) l10n.skinsUpdateAllDone(updated),
    if (failed > 0) l10n.skinsUpdateAllFailed(failed),
  ];
  if (parts.isEmpty) return;
  showAppSnackBarOn(messenger, parts.join(' · '));
}

String _failureReason(AppLocalizations l10n, SkinInstallResult result) =>
    switch (result) {
      SkinInstalled() => '',
      SkinInstallPrepareFailed(:final failure) => switch (failure) {
        DownloadFailed(:final failure) => switch (failure.kind) {
          FetchFailureKind.network ||
          FetchFailureKind.timeout ||
          FetchFailureKind.cancelled => l10n.pluginsLoadReasonNetwork,
          FetchFailureKind.badStatus => l10n.pluginsLoadReasonNotFound,
          FetchFailureKind.tooLarge => l10n.pluginsLoadReasonTooLarge,
          FetchFailureKind.blockedAddress ||
          FetchFailureKind.invalidUrl => l10n.pluginsLoadReasonBlocked,
        },
        EntryNeedsNewerApp() => l10n.pluginsReasonNeedsNewerApp,
        _ => l10n.pluginsReasonInvalidManifestPlain,
      },
      SkinInstallRefused(:final failure, :final decodeProblem) =>
        decodeProblem != null
            ? l10n.skinsReasonDecodeFailed(
                decodeProblem.asset,
                decodeProblem.reason,
              )
            : switch (failure) {
                InstallFailure.catalogMismatch => l10n.pluginsMismatchTitle,
                InstallFailure.needsNewerApp => l10n.pluginsReasonNeedsNewerApp,
                InstallFailure.otherOrigin => l10n.skinsReasonOtherOrigin,
                InstallFailure.sameVersion => l10n.skinsReasonSameVersion,
                InstallFailure.olderVersion => l10n.skinsReasonOlderVersion,
                _ => l10n.pluginsLoadReasonStorage,
              },
    };
