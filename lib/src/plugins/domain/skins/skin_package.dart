import 'dart:typed_data';

import '../package/skin_warning.dart';
import 'skin_manifest.dart';

/// Validated preview image bytes for one skin part from a package zip.
///
/// Missing or broken previews do not block reading the skin; the corresponding
/// slot is null and the UI shows an empty tile.
class SkinPreviewImages {
  const SkinPreviewImages({this.light, this.dark});

  static const empty = SkinPreviewImages();

  /// Validated PNG/WebP bytes for the light theme, or null (empty tile).
  final Uint8List? light;

  /// Validated PNG/WebP bytes for the dark theme, or null (empty tile).
  final Uint8List? dark;

  /// True when the light theme preview fell back to an empty tile.
  bool get lightEmptyTile => light == null;

  /// True when the dark theme preview fell back to an empty tile.
  bool get darkEmptyTile => dark == null;

  /// True when neither theme has a usable preview image.
  bool get isEmptyTile => light == null && dark == null;

  /// True when at least one theme has no usable preview image.
  bool get hasEmptyTile => light == null || dark == null;
}

/// A validated skin package read from a zip, ready for preview or install.
class SkinPackage {
  const SkinPackage({
    required this.manifestBytes,
    required this.manifestText,
    required this.manifest,
    required this.assets,
    required this.previews,
    required this.warnings,
    required this.sha256,
    required this.size,
  });

  /// Exact `skin.json` bytes from the zip.
  final Uint8List manifestBytes;

  /// UTF-8 text of `skin.json`.
  final String manifestText;

  /// Parsed `skin.json` fields.
  final SkinManifest manifest;

  /// Referenced `assets/` files by bare file name (`t.png`, `vinyl.json`).
  final Map<String, Uint8List> assets;

  /// Validated preview images of each part, by name (light/dark, or empty
  /// tile slots).
  final Map<String, SkinPreviewImages> previews;

  SkinPreviewImages previewImagesOf(String part) =>
      previews[part] ?? SkinPreviewImages.empty;

  SkinPreviewImages get seekbarPreview => previewImagesOf('seekbar');

  /// Bounded non-fatal warnings from `skin.json` and preview image checks.
  final SkinWarnings warnings;

  /// Lower-case hex SHA-256 of the zip file.
  final String sha256;

  /// Size of the zip file in bytes.
  final int size;
}
