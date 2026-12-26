import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../preview/skin_preview_capture.dart';

/// The preview of a part drawn from its block of `skin.json` alone. The seek
/// bar is not one: its files are decoded first.
abstract class SkinPartPreview {
  const SkinPartPreview();

  /// The part's name.
  String get part;

  /// The moving preview, on the made-up song.
  Widget stage({required bool translated});

  /// The light and dark still pictures of the package.
  Future<SkinPreviewPngPair> capture(ui.FlutterView? view);
}
