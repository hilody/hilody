import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart'
    show BuildContext, ScaffoldMessenger;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../playback/domain/seek_skin_random.dart';
import '../../../playback/domain/seek_style_choice.dart';
import '../../../playback/state/seek_skin_random_provider.dart';
import '../../../plugins/domain/skins/skin_install_result.dart';
import '../../../plugins/state/skins/skin_ops.dart';
import '../flows/skin_remove_flow.dart';
import '../flows/skin_update_flow.dart';
import '../problems/skin_problem_dialog.dart';
import 'skin_preview_target.dart';

final _log = Logger('skin_preview_actions');

void _logWriteFailure(String action, Future<Object?> future) {
  unawaited(() async {
    try {
      await future;
    } on Object catch (e, st) {
      _log.warning('$action failed: $e', e, st);
    }
  }());
}

/// Shows the "Đang dùng {name}" SnackBar with Hoàn tác for an already-applied
/// [selection] of [installId].
void showUsedSkinSnackBar(
  BuildContext context, {
  required String installId,
  required String name,
  required SeekStyleSelectionResult selection,
}) {
  if (!selection.changed) return;
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final applied = SkinSeekStyle(installId);
  showAppSnackBarOn(
    messenger,
    selection.turnedOffRandom
        ? l10n.skinsSeekBarUsingRandomOff(name)
        : l10n.skinsSeekBarUsing(name),
    actionLabel: l10n.settingsSeekBarColourUndo,
    onAction: () => _logWriteFailure(
      'undoing seek bar skin choice',
      container
          .read(seekRandomStateProvider.notifier)
          .undoChooseStyle(selection, applied: applied),
    ),
  );
}

/// Applies [installId] as the chosen seek bar skin from Xem thử, turning
/// random-per-song off when active, and shows a SnackBar with Hoàn tác.
void useSkinFromPreview(
  BuildContext context, {
  required String installId,
  required String name,
}) {
  final container = ProviderScope.containerOf(context, listen: false);
  final next = SkinSeekStyle(installId);
  final result = container
      .read(seekRandomStateProvider.notifier)
      .chooseStyle(next);
  if (!result.changed) return;
  _logWriteFailure('choosing seek bar skin', result.persisted);
  showUsedSkinSnackBar(
    context,
    installId: installId,
    name: name,
    selection: result,
  );
}

/// Shows the problem dialog for a refused install from Xem thử.
Future<void> showRefusedSkinInstallDialog(
  BuildContext context,
  SkinInstallRefused result, {
  required SkinPreviewTarget target,
}) {
  final l10n = AppLocalizations.of(context);
  final (subject, isFile) = previewTargetSubject(target);
  final repoLabel = switch (target) {
    CatalogSkinPreviewTarget(:final item) => item.sourceRepoName,
    _ => null,
  };
  return showSkinProblemDialog(
    context,
    skinProblemOfRefused(
      l10n,
      result,
      subject: subject,
      isFile: isFile,
      repoLabel: repoLabel,
    ),
  );
}

/// Subject label and whether [target] is a local `.zip` file.
(String subject, bool isFile) previewTargetSubject(SkinPreviewTarget target) =>
    switch (target) {
      FileSkinPreviewTarget(:final document) => (document.name, true),
      CatalogSkinPreviewTarget(:final item) => (item.name, false),
      InstalledSkinPreviewTarget(:final installId) => (installId, false),
    };

/// Runs the in-place skin update flow from Xem thử.
Future<void> updateSkinFromPreview(
  BuildContext context,
  SkinOps ops, {
  required String installId,
  required String name,
}) => updateSkinInPlace(context, ops, installId: installId, name: name);

/// Runs the removal flow from Xem thử and returns whether the skin was removed.
Future<bool> removeSkinFromPreview(
  BuildContext context,
  SkinOps ops, {
  required String installId,
  required String name,
}) => removeSkinFlow(context, ops, installId: installId, name: name);
