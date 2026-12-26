import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' show ScaffoldMessenger;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../platform/domain/document_picker.dart';
import '../../../platform/state/document_picker_provider.dart';
import '../../../plugins/domain/skins/skin_store_models.dart';
import '../../../plugins/state/skins/skin_ops.dart';
import '../flows/skin_remove_flow.dart';
import '../flows/skin_update_flow.dart';
import '../preview/skin_preview_target.dart';
import '../skin_paths.dart';

const _skinZipFilter = DocumentFilter(
  label: 'Skin (.zip)',
  extensions: ['zip'],
  mimeTypes: ['application/zip', 'application/x-zip-compressed'],
);

/// Actions executed from `SkinStorePage` (preview, update, update-all, remove,
/// install from `.zip` file). Overridable in widget tests.
class SkinStoreActions {
  const SkinStoreActions({
    this.onOpenPreview,
    this.onUpdate,
    this.onUpdateAll,
    this.onRemove,
    this.onInstallFromFile,
  });

  /// [part] is the one the card showed.
  final void Function(BuildContext context, SkinStoreItem item, {String? part})?
  onOpenPreview;
  final void Function(BuildContext context, SkinStoreItem item)? onUpdate;
  final void Function(BuildContext context)? onUpdateAll;
  final void Function(BuildContext context, SkinStoreItem item)? onRemove;
  final void Function(BuildContext context)? onInstallFromFile;
}

final skinStoreActionsProvider = Provider<SkinStoreActions>(
  _wiredSkinStoreActions,
);

SkinStoreActions _wiredSkinStoreActions(Ref ref) {
  SkinOps ops() => ref.read(skinOpsProvider);
  return SkinStoreActions(
    onOpenPreview: (context, item, {part}) {
      final target = item.installed != null
          ? InstalledSkinPreviewTarget(item.installId, part: part)
          : CatalogSkinPreviewTarget(item, part: part);
      unawaited(context.push(SkinPaths.preview, extra: target));
    },
    onUpdate: (context, item) => unawaited(
      updateSkinInPlace(
        context,
        ops(),
        installId: item.installId,
        name: item.name,
      ),
    ),
    onUpdateAll: (context) => unawaited(updateAllSkins(context, ops())),
    onRemove: (context, item) => unawaited(
      removeSkinFlow(
        context,
        ops(),
        installId: item.installId,
        name: item.name,
      ),
    ),
    onInstallFromFile: (context) => unawaited(
      installSkinFromFile(context, ref.read(documentPickerProvider)),
    ),
  );
}

/// Opens the system file picker for a `.zip` skin package, then opens Xem thử
/// for that file.
Future<void> installSkinFromFile(
  BuildContext context,
  DocumentPicker picker,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = AppLocalizations.of(context);
  final PickedDocument? doc;
  try {
    doc = await picker.openDocument(_skinZipFilter);
  } on DocumentPickerException {
    showAppSnackBarOn(messenger, l10n.pluginsPkgFilePickerFailed);
    return;
  }
  if (doc == null || !context.mounted) return;
  await context.push(SkinPaths.preview, extra: FileSkinPreviewTarget(doc));
}
