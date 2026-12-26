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

Future<void> _safeDiscard(DocumentPicker picker, SaveTarget target) async {
  try {
    await picker.discard(target);
  } on Object catch (e, st) {
    _log.warning('Failed to discard preview export target', e, st);
  }
}

/// Renders both Light and Dark 800×320 preview PNGs of every part of the skin
/// shown in Xem thử, packs them into one deterministic `.zip`
/// (`preview/<part>-light.png` + `preview/<part>-dark.png`) before opening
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
  @visibleForTesting Widget Function(Widget frame)? wrapFrame,
}) async {
  final draw = data.draw;
  final currentDecoded = data.decoded;
  final partPreview = data.partPreview;
  if (draw == null
      ? partPreview == null
      : currentDecoded == null ||
            currentDecoded.isLoading ||
            !currentDecoded.hasValue) {
    return;
  }

  // Capture all widget/provider dependencies synchronously before any await so
  // popping or replacing the page never touches a disposed context/container.
  final root = Navigator.of(context, rootNavigator: true).context;
  final route = ModalRoute.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(root);
  final targetView = view ?? View.maybeOf(context);
  final loader = container.read(seekSkinLoaderProvider);
  final picker = container.read(documentPickerProvider);
  final suggestedName = suggestedSkinPreviewZipName(
    data.skinId ?? previewPackage?.manifest.id,
  );

  bool isOriginActive() =>
      context.mounted && (route == null || route.isCurrent);

  // What draws the two pictures of the seek bar; null once the page is left.
  Future<SkinPreviewPngPair?> Function()? seekBar;
  if (draw != null) {
    final settled = currentDecoded!.requireValue;
    if (settled.problems.isNotEmpty) {
      showAppSnackBarOn(
        messenger,
        l10n.skinsPreviewExportBrokenAsset(settled.problems.keys.first),
      );
      return;
    }

    final Future<DecodedSkin?> Function() decode;
    if (previewPackage != null) {
      decode = () => decodeSkin(
        seekbarSpecForPreview(previewPackage.manifest),
        previewPackage.assets,
        skinPreviewPixelRatio,
        loader: loader,
      );
    } else if (draw.skin != null) {
      decode = () => decodeInstalledSkin(
        draw.skin!,
        skinPreviewPixelRatio,
        loader: loader,
      );
    } else {
      return;
    }
    seekBar = () async {
      final decoded = await decode();
      if (decoded == null) {
        if (!isOriginActive()) return null;
        throw StateError('Skin decode cancelled before preview capture');
      }
      try {
        if (!isOriginActive()) return null;
        return await captureSkinPreviewPairFromDecoded(
          draw: draw,
          decoded: decoded,
          view: targetView,
          wrapFrame: wrapFrame,
        );
      } finally {
        decoded.dispose();
      }
    };
  }

  final Uint8List zipBytes;
  try {
    final pictures = <String, SkinPreviewPngPair>{
      if (partPreview != null)
        partPreview.part: await partPreview.capture(targetView),
    };
    if (seekBar != null) {
      if (!isOriginActive()) return;
      final pair = await seekBar();
      if (pair == null) return;
      pictures['seekbar'] = pair;
    }
    if (!isOriginActive()) return;
    zipBytes = buildSkinPreviewZip(pictures);
  } on SkinPreviewAssetException catch (e, st) {
    if (!isOriginActive()) return;
    _log.warning('Skin preview export refused: broken asset', e, st);
    showAppSnackBarOn(
      messenger,
      l10n.skinsPreviewExportBrokenAsset(e.firstAsset),
    );
    return;
  } on Object catch (e, st) {
    if (!isOriginActive()) return;
    _log.severe('Skin preview render failed before saving', e, st);
    showAppSnackBarOn(messenger, l10n.skinsPreviewExportFailed);
    return;
  }

  if (!isOriginActive()) return;

  try {
    final exportFn = picker.exportDocument;
    if (exportFn != null) {
      final savedName = await exportFn(suggestedName, zipBytes);
      if (savedName != null) {
        showAppSnackBarOn(messenger, l10n.skinsPreviewExportSaved(savedName));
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
    // Once a save target exists, finish writing it or discard it on any error.
    final Result<void, DocumentError> written;
    try {
      written = await picker.write(target, zipBytes);
    } on Object {
      await _safeDiscard(picker, target);
      rethrow;
    }
    switch (written) {
      case Ok():
        showAppSnackBarOn(messenger, l10n.skinsPreviewExportSaved(target.name));
      case Err():
        await _safeDiscard(picker, target);
        showAppSnackBarOn(messenger, l10n.skinsPreviewExportFailed);
    }
  } on DocumentPickerException catch (e, st) {
    if (e.failure == DocumentPickerFailure.busy) return;
    _log.warning('Skin preview save dialog failed', e, st);
    showAppSnackBarOn(messenger, l10n.skinsPreviewExportFailed);
  } on Object catch (e, st) {
    _log.severe('Skin preview export failed', e, st);
    showAppSnackBarOn(messenger, l10n.skinsPreviewExportFailed);
  }
}
