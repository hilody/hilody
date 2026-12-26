import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart'
    show BuildContext, ScaffoldMessenger;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../plugins/domain/skins/skin_install_result.dart';
import '../../../plugins/state/skins/skin_ops.dart';
import '../flows/skin_remove_flow.dart';
import '../flows/skin_update_flow.dart';
import '../parts/skin_part_screen.dart';
import '../problems/skin_problem_dialog.dart';
import 'skin_preview_target.dart';

/// Shows the "Đang dùng {name}" SnackBar with Hoàn tác for a skin just [used].
void showUsedSkinSnackBar(
  BuildContext context, {
  required String name,
  required SkinUsed used,
}) {
  final l10n = AppLocalizations.of(context);
  showAppSnackBarOn(
    ScaffoldMessenger.of(context),
    used.message(l10n, name),
    actionLabel: l10n.settingsSeekBarColourUndo,
    onAction: used.undo,
  );
}

/// Chooses [installId] for [parts] from Xem thử; [set]: the package has more
/// parts than one.
void useSkinFromPreview(
  BuildContext context, {
  required String installId,
  required String name,
  required List<String> parts,
  bool set = false,
}) {
  final container = ProviderScope.containerOf(context, listen: false);
  final used = useSkinParts({
    for (final part in parts.map(skinPartScreen))
      part: () => part.use(container, installId),
  }, set: set);
  if (used != null) showUsedSkinSnackBar(context, name: name, used: used);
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
