import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../lyrics/state/lyrics_style_follows_skins_provider.dart';
import '../../../plugins/domain/install/install_result.dart';
import '../../../plugins/domain/install/prepare_result.dart';
import '../../../plugins/domain/net/fetch_failure.dart';
import '../../../plugins/domain/skins/skin_install_result.dart';
import '../../../plugins/state/skins/skin_ops.dart';
import '../../plugins/updates/update_failures.dart';

/// Updates one installed repository skin in place and reports the outcome via
/// a SnackBar; a cancel says nothing.
Future<SkinInstallResult> updateSkinInPlace(
  BuildContext context,
  SkinOps ops, {
  required String installId,
  required String name,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = AppLocalizations.of(context);
  final failures = _failuresOf(context);
  _followLyricsStyle(context);
  failures.clear(installId);
  final result = await ops.update(installId);
  if (result is SkinInstalled) {
    showAppSnackBarOn(messenger, l10n.skinsUpdated(name));
  } else if (!_cancelled(result)) {
    final reason = _failureReason(l10n, result);
    failures.set(installId, l10n.pluginsUpdateFailedLine(reason));
    showAppSnackBarOn(messenger, l10n.skinsUpdateFailed(name, reason));
  }
  return result;
}

/// Runs "Cập nhật tất cả" for skins and shows a summary SnackBar.
Future<void> updateAllSkins(BuildContext context, SkinOps ops) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = AppLocalizations.of(context);
  // Taken before the wait: each card is written as its item ends, also when the
  // page is gone by then.
  final failures = _failuresOf(context);
  _followLyricsStyle(context);
  final state = await ops.updateAll(
    onStart: failures.clear,
    onDone: (id, result) {
      if (result is SkinInstalled ||
          _cancelled(result) ||
          _alreadyNewest(result)) {
        return;
      }
      failures.set(
        id,
        l10n.pluginsUpdateFailedLine(_failureReason(l10n, result)),
      );
    },
  );
  var updated = 0;
  var failed = 0;
  for (final outcome in state.outcomes) {
    if (outcome.result is SkinInstalled) {
      updated++;
    } else if (!_cancelled(outcome.result) && !_alreadyNewest(outcome.result)) {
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

/// Read before an update, to see what the new version drops.
void _followLyricsStyle(BuildContext context) => ProviderScope.containerOf(
  context,
  listen: false,
).read(lyricsStyleFollowsSkinsProvider);

UpdateFailures _failuresOf(BuildContext context) => ProviderScope.containerOf(
  context,
  listen: false,
).read(updateFailuresProvider.notifier);

bool _cancelled(SkinInstallResult result) =>
    result is SkinInstallPrepareFailed && result.failure is PrepareCancelled;

/// Updated on its own before "Cập nhật tất cả" reached it: nothing to do.
bool _alreadyNewest(SkinInstallResult result) =>
    result is SkinInstallRefused &&
    result.failure == InstallFailure.noNewerVersion;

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
