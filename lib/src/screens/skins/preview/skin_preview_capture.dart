import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../../foundation/result.dart';
import '../../../playback/domain/seek_style_draw.dart';
import '../../../playback/domain/seek_style_resolver.dart';
import '../../../playback/domain/seek_style_tuning.dart';
import '../../../playback/domain/skin_seek_style.dart';
import '../../../playback/state/seek_skin_providers.dart';
import '../../../plugins/domain/package/package_problem.dart';
import '../../../plugins/domain/skins/skin_package.dart';
import '../../../plugins/domain/skins/skin_package_reader.dart';
import 'skin_preview_frame.dart';

/// Thrown when a skin's assets failed to decode so a faithful preview image
/// cannot be produced.
class SkinPreviewAssetException implements Exception {
  const SkinPreviewAssetException(this.problems);

  /// Asset name -> decode failure reason from [DecodedSkin.problems].
  final Map<String, String> problems;

  /// First broken asset name reported to the user or CLI.
  String get firstAsset => problems.keys.first;

  @override
  String toString() {
    final details = problems.entries
        .map((e) => '${e.key}: ${e.value}')
        .join(', ');
    return 'SkinPreviewAssetException($details)';
  }
}

/// Encoded light and dark 800×320 PNG bytes for one seekbar skin.
typedef SkinPreviewPngPair = ({Uint8List light, Uint8List dark});

/// Rasterises [widget] off-screen at [logicalSize] and [pixelRatio] into PNG
/// bytes using an isolated [PipelineOwner], [BuildOwner], and [RenderView].
///
/// Disposes both the rasterised [ui.Image] (audit 16-13) and the temporary
/// element/render pipeline before returning, without touching the active UI
/// tree or flashing anything on screen.
Future<Uint8List> captureWidgetPng(
  Widget widget, {
  required Size logicalSize,
  required double pixelRatio,
  ui.FlutterView? view,
}) async {
  final targetView =
      view ??
      WidgetsBinding.instance.platformDispatcher.implicitView ??
      WidgetsBinding.instance.platformDispatcher.views.first;
  final repaintBoundary = RenderRepaintBoundary();
  final renderView = RenderView(
    view: targetView,
    child: repaintBoundary,
    configuration: ViewConfiguration(
      logicalConstraints: BoxConstraints.tight(logicalSize),
      physicalConstraints: BoxConstraints.tight(logicalSize * pixelRatio),
      devicePixelRatio: pixelRatio,
    ),
  );
  final pipelineOwner = PipelineOwner();
  final focusManager = FocusManager();
  final buildOwner = BuildOwner(focusManager: focusManager);

  pipelineOwner.rootNode = renderView;
  renderView.prepareInitialFrame();

  final rootElement = RenderObjectToWidgetAdapter<RenderBox>(
    container: repaintBoundary,
    child: widget,
  ).attachToRenderTree(buildOwner);

  try {
    buildOwner
      ..buildScope(rootElement)
      ..finalizeTree();
    pipelineOwner
      ..flushLayout()
      ..flushCompositingBits()
      ..flushPaint();

    final image = await repaintBoundary.toImage(pixelRatio: pixelRatio);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) {
        throw StateError('Failed to encode preview image as PNG');
      }
      return data.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    RenderObjectToWidgetAdapter<RenderBox>(container: repaintBoundary)
        .attachToRenderTree(buildOwner, rootElement);
    buildOwner
      ..buildScope(rootElement)
      ..finalizeTree();
    pipelineOwner.rootNode = null;
    renderView.child = null;
    repaintBoundary.dispose();
    renderView.dispose();
    pipelineOwner.dispose();
    focusManager.dispose();
  }
}

/// Captures light and dark 800×320 PNG previews from an already-decoded
/// [decoded] skin at [skinPreviewPixelRatio].
///
/// Refuses with [SkinPreviewAssetException] when [decoded.problems] is not
/// empty. Caller retains ownership of [decoded].
Future<SkinPreviewPngPair> captureSkinPreviewPairFromDecoded({
  required SeekStyleDraw draw,
  required DecodedSkin decoded,
  double frozenTime = skinPreviewFrozenTime,
  ui.FlutterView? view,
}) async {
  if (decoded.problems.isNotEmpty) {
    throw SkinPreviewAssetException(Map.unmodifiable(decoded.problems));
  }
  final light = await captureWidgetPng(
    SkinPreviewFrame(
      draw: draw,
      decoded: decoded,
      brightness: Brightness.light,
      frozenTime: frozenTime,
    ),
    logicalSize: skinPreviewLogicalSize,
    pixelRatio: skinPreviewPixelRatio,
    view: view,
  );
  final dark = await captureWidgetPng(
    SkinPreviewFrame(
      draw: draw,
      decoded: decoded,
      brightness: Brightness.dark,
      frozenTime: frozenTime,
    ),
    logicalSize: skinPreviewLogicalSize,
    pixelRatio: skinPreviewPixelRatio,
    view: view,
  );
  return (light: light, dark: dark);
}

/// Decodes a skin at [skinPreviewPixelRatio] using [decode], refuses on any
/// asset problem, captures light and dark PNGs, and disposes the [DecodedSkin].
Future<SkinPreviewPngPair> renderSkinPreviewPair({
  required SeekStyleDraw draw,
  required Future<DecodedSkin?> Function() decode,
  double frozenTime = skinPreviewFrozenTime,
  ui.FlutterView? view,
}) async {
  final decoded = await decode();
  if (decoded == null) {
    throw StateError('Skin decode cancelled before preview capture');
  }
  try {
    return await captureSkinPreviewPairFromDecoded(
      draw: draw,
      decoded: decoded,
      frozenTime: frozenTime,
      view: view,
    );
  } finally {
    decoded.dispose();
  }
}

/// Builds a [SeekStyleDraw] for an in-memory [SkinPackage].
SeekStyleDraw skinPreviewDrawOfPackage(
  SkinPackage package, {
  String installId = '',
}) {
  final m = package.manifest;
  final style = InstalledSkinSeekStyle(
    installId: installId,
    name: m.name,
    version: m.version,
    sha256: package.sha256,
    revision: 0,
    author: m.author,
    description: m.description,
    spec: m.seekbar,
  );
  return seekStyleDrawOf(DrawnSkin(style), SeekStyleTuning.empty);
}

/// Decodes [package] at DPR 2 and renders its light and dark PNG previews.
Future<SkinPreviewPngPair> renderSkinPackagePreviewPair(
  SkinPackage package, {
  double frozenTime = skinPreviewFrozenTime,
  ui.FlutterView? view,
}) {
  final draw = skinPreviewDrawOfPackage(package);
  return renderSkinPreviewPair(
    draw: draw,
    decode: () => decodeSkin(
      package.manifest.seekbar,
      package.assets,
      skinPreviewPixelRatio,
    ),
    frozenTime: frozenTime,
    view: view,
  );
}

/// Parses a `.zip` skin package via [readSkinPackage], decodes it at DPR 2,
/// and renders both light and dark 800×320 PNG previews.
///
/// Throws [PackageProblemError] when the zip or manifest/assets are invalid,
/// and [SkinPreviewAssetException] when any asset fails image/Lottie decoding.
Future<({String id, Uint8List light, Uint8List dark})> renderSkinZipPreviewPair(
  Uint8List zipBytes, {
  double frozenTime = skinPreviewFrozenTime,
  ui.FlutterView? view,
}) async {
  final package = switch (readSkinPackage(zipBytes)) {
    Ok(:final value) => value,
    Err(:final error) => throw PackageProblemError(error),
  };
  final pair = await renderSkinPackagePreviewPair(
    package,
    frozenTime: frozenTime,
    view: view,
  );
  return (id: package.manifest.id, light: pair.light, dark: pair.dark);
}
