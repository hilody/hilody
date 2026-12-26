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
import '../../../plugins/domain/package/seekbar_spec.dart';
import '../../../plugins/domain/package/seekbar_track_read.dart';
import '../../../plugins/domain/skins/skin_manifest.dart';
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

bool _containsErrorWidget(Element root) {
  var found = false;
  void visit(Element element) {
    if (found) return;
    if (element.widget is ErrorWidget) {
      found = true;
      return;
    }
    element.visitChildren(visit);
  }

  visit(root);
  return found;
}

bool _containsRenderErrorBox(RenderObject root) {
  var found = false;
  void visit(RenderObject object) {
    if (found) return;
    if (object is RenderErrorBox) {
      found = true;
      return;
    }
    object.visitChildren(visit);
  }

  visit(root);
  return found;
}

/// Rasterises [widget] off-screen at [logicalSize] and [pixelRatio] into PNG
/// bytes using an isolated [PipelineOwner], [BuildOwner], and [RenderView].
///
/// Captures framework build/layout/paint errors (forwarding them to the
/// existing [FlutterError.onError] and restoring it before any `await`) and
/// rejects any subtree containing an [ErrorWidget] / [RenderErrorBox], so a
/// broken render never encodes a partial image.
///
/// Disposes both the rasterised [ui.Image] (audit 16-13) and every temporary
/// element/render pipeline resource via staged `finally` blocks before
/// returning, without touching the active UI tree or flashing anything on
/// screen.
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
  try {
    final renderView = RenderView(
      view: targetView,
      child: repaintBoundary,
      configuration: ViewConfiguration(
        logicalConstraints: BoxConstraints.tight(logicalSize),
        physicalConstraints: BoxConstraints.tight(logicalSize * pixelRatio),
        devicePixelRatio: pixelRatio,
      ),
    );
    try {
      final pipelineOwner = PipelineOwner();
      try {
        final focusManager = FocusManager();
        try {
          final buildOwner = BuildOwner(focusManager: focusManager);
          pipelineOwner.rootNode = renderView;
          try {
            renderView.prepareInitialFrame();
            RenderObjectToWidgetElement<RenderBox>? rootElement;
            try {
              final capturedErrors = <FlutterErrorDetails>[];
              final previousOnError = FlutterError.onError;
              FlutterError.onError = (details) {
                capturedErrors.add(details);
                previousOnError?.call(details);
              };
              try {
                rootElement = RenderObjectToWidgetAdapter<RenderBox>(
                  container: repaintBoundary,
                  child: widget,
                ).attachToRenderTree(buildOwner);
                buildOwner
                  ..buildScope(rootElement)
                  ..finalizeTree();
                pipelineOwner
                  ..flushLayout()
                  ..flushCompositingBits()
                  ..flushPaint();
              } finally {
                FlutterError.onError = previousOnError;
              }

              if (capturedErrors.isNotEmpty) {
                throw StateError(
                  'Preview capture failed during rendering: '
                  '${capturedErrors.first.exceptionAsString()}',
                );
              }
              if (_containsErrorWidget(rootElement) ||
                  _containsRenderErrorBox(repaintBoundary)) {
                throw StateError('Preview capture produced an ErrorWidget');
              }

              final image = await repaintBoundary.toImage(
                pixelRatio: pixelRatio,
              );
              try {
                final data = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                if (data == null) {
                  throw StateError('Failed to encode preview image as PNG');
                }
                return data.buffer.asUint8List();
              } finally {
                image.dispose();
              }
            } finally {
              if (rootElement != null) {
                try {
                  RenderObjectToWidgetAdapter<RenderBox>(
                    container: repaintBoundary,
                  ).attachToRenderTree(buildOwner, rootElement);
                  buildOwner.buildScope(rootElement);
                } finally {
                  buildOwner.finalizeTree();
                }
              }
            }
          } finally {
            pipelineOwner.rootNode = null;
          }
        } finally {
          focusManager.dispose();
        }
      } finally {
        pipelineOwner.dispose();
      }
    } finally {
      try {
        renderView.child = null;
      } finally {
        renderView.dispose();
      }
    }
  } finally {
    repaintBoundary.dispose();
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
  Widget Function(Widget frame)? wrapFrame,
}) async {
  if (decoded.problems.isNotEmpty) {
    throw SkinPreviewAssetException(Map.unmodifiable(decoded.problems));
  }
  Widget buildFrame(Brightness brightness) {
    final frame = SkinPreviewFrame(
      draw: draw,
      decoded: decoded,
      brightness: brightness,
      frozenTime: frozenTime,
    );
    return wrapFrame != null ? wrapFrame(frame) : frame;
  }

  final light = await captureWidgetPng(
    buildFrame(Brightness.light),
    logicalSize: skinPreviewLogicalSize,
    pixelRatio: skinPreviewPixelRatio,
    view: view,
  );
  final dark = await captureWidgetPng(
    buildFrame(Brightness.dark),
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

/// Xem thử and the export draw the seek bar: a skin without one gets the
/// flat bar.
SeekbarSpec seekbarSpecForPreview(SkinManifest manifest) =>
    manifest.seekbar ?? const SeekbarSpec(track: defaultSeekbarTrack);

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
    spec: seekbarSpecForPreview(m),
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
      seekbarSpecForPreview(package.manifest),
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
