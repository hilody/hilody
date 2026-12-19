import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/result.dart';
import '../../../platform/domain/document_picker.dart';
import '../../../platform/state/document_picker_provider.dart';
import '../../../playback/state/seek_skin_providers.dart';
import '../../../plugins/domain/skins/skin_package.dart';
import '../../../plugins/domain/skins/skin_preview_archive.dart';
import '../state/skin_preview_view_provider.dart';
import 'skin_preview_capture.dart';
import 'skin_preview_frame.dart';

final _log = Logger('skins.preview_export');

/// Document picker filter for the exported preview `.zip` archive.
const DocumentFilter skinPreviewZipFilter = DocumentFilter(
  label: 'ZIP (.zip)',
  extensions: ['zip'],
  mimeTypes: ['application/zip'],
);

void _toast(ScaffoldMessengerState messenger, String message) {
  if (messenger.mounted) showAppSnackBarOn(messenger, message);
}

/// Renders both Light and Dark 800×320 preview PNGs for the skin currently
/// shown in Xem thử, packs them into one deterministic `.zip`
/// (`preview/seekbar-light.png` + `preview/seekbar-dark.png`) before opening
/// the save dialog, and saves via [DocumentPicker].
///
/// Follows the 7-step D4 export flow:
/// 1. Caller holds the busy guard;
/// 2. Refuses when decode has not settled or reported broken assets; re-decodes
///    at DPR 2, renders both themes off-screen, disposes [DecodedSkin], and
///    builds the deterministic zip before opening the save dialog;
/// 3. Uses `exportDocument` on iOS and `createDocument(..., filter: zip)` on
///    other platforms;
/// 4. Prompts `confirmAction` on Linux when `target.exists`;
/// 5. Writes bytes and calls `discard(target)` on write failure;
/// 6. Shows SnackBar with the real saved file name;
/// 7. Ignores `DocumentPickerFailure.busy` and cancellation silently; logs and
///    shows an error SnackBar for broken assets or any other failure (`on Object`).
Future<void> exportSkinPreviewZip(
  BuildContext context, {
  required SkinPreviewViewData data,
  SkinPackage? previewPackage,
  ui.FlutterView? view,
}) async {
  final draw = data.draw;
  final currentDecoded = data.decoded;
  if (draw == null ||
      currentDecoded == null ||
      currentDecoded.isLoading ||
      !currentDecoded.hasValue) {
    return;
  }

  final root = Navigator.of(context, rootNavigator: true).context;
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(root);
  final targetView = view ?? View.maybeOf(context);

  final settled = currentDecoded.requireValue;
  if (settled.problems.isNotEmpty) {
    _toast(
      messenger,
      l10n.skinsPreviewExportBrokenAsset(settled.problems.keys.first),
    );
    return;
  }

  final loader = container.read(seekSkinLoaderProvider);
  final Future<DecodedSkin?> Function() decode;
  if (previewPackage != null) {
    decode = () => decodeSkin(
      previewPackage.manifest.seekbar,
      previewPackage.assets,
      skinPreviewPixelRatio,
      loader: loader,
    );
  } else if (draw.skin != null) {
    decode = () =>
        decodeInstalledSkin(draw.skin!, skinPreviewPixelRatio, loader: loader);
  } else {
    return;
  }

  final Uint8List zipBytes;
  try {
    final pair = await renderSkinPreviewPair(
      draw: draw,
      decode: decode,
      view: targetView,
    );
    zipBytes = buildSkinPreviewZip(lightPng: pair.light, darkPng: pair.dark);
  } on SkinPreviewAssetException catch (e, st) {
    _log.warning('Skin preview export refused: broken asset', e, st);
    _toast(messenger, l10n.skinsPreviewExportBrokenAsset(e.firstAsset));
    return;
  } on Object catch (e, st) {
    _log.severe('Skin preview render failed before saving', e, st);
    _toast(messenger, l10n.skinsPreviewExportFailed);
    return;
  }

  final picker = container.read(documentPickerProvider);
  final suggestedName = suggestedSkinPreviewZipName(
    data.skinId ?? previewPackage?.manifest.id,
  );
  try {
    final exportFn = picker.exportDocument;
    if (exportFn != null) {
      final savedName = await exportFn(suggestedName, zipBytes);
      if (savedName != null) {
        _toast(messenger, l10n.skinsPreviewExportSaved(savedName));
      }
      return;
    }
    final target = await picker.createDocument(
      suggestedName: suggestedName,
      filter: skinPreviewZipFilter,
    );
    if (target == null) return;
    if (target.exists) {
      if (!root.mounted) return;
      final replace = await confirmAction(
        root,
        title: l10n.playlistM3uReplaceTitle(target.name),
        confirmLabel: l10n.m3uExportReplace,
        destructive: true,
      );
      if (!replace) return;
    }
    final written = await picker.write(target, zipBytes);
    switch (written) {
      case Ok():
        _toast(messenger, l10n.skinsPreviewExportSaved(target.name));
      case Err():
        await picker.discard(target);
        _toast(messenger, l10n.skinsPreviewExportFailed);
    }
  } on DocumentPickerException catch (e, st) {
    if (e.failure == DocumentPickerFailure.busy) return;
    _log.warning('Skin preview save dialog failed', e, st);
    _toast(messenger, l10n.skinsPreviewExportFailed);
  } on Object catch (e, st) {
    _log.severe('Skin preview export failed', e, st);
    _toast(messenger, l10n.skinsPreviewExportFailed);
  }
}
