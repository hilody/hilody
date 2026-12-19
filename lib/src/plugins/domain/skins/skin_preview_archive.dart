import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Fixed entry timestamp (2025-01-01 00:00:00 UTC) so preview zip exports are
/// byte-for-byte deterministic across runs.
const int skinPreviewZipTimestamp = 1735689600;

/// Archive path of the light-theme seekbar preview inside the exported zip.
const String skinPreviewZipLightPath = 'preview/seekbar-light.png';

/// Archive path of the dark-theme seekbar preview inside the exported zip.
const String skinPreviewZipDarkPath = 'preview/seekbar-dark.png';

final RegExp _unsafeSlugChars = RegExp(r'[^a-zA-Z0-9_-]+');
final RegExp _edgeTrimChars = RegExp(r'^[-_]+|[-_]+$');

/// Suggested `.zip` file name for a skin's exported preview images:
/// `<safe-id>-preview.zip`, falling back to `skin-preview.zip`.
String suggestedSkinPreviewZipName(String? skinId) {
  final raw = (skinId ?? '').trim();
  final cleaned = raw
      .replaceAll(_unsafeSlugChars, '-')
      .replaceAll(_edgeTrimChars, '');
  final stem = cleaned.isEmpty ? 'skin' : cleaned;
  return '$stem-preview.zip';
}

/// Packs [lightPng] and [darkPng] into a deterministic zip archive matching
/// the skin folder layout (`preview/seekbar-light.png` and
/// `preview/seekbar-dark.png`).
Uint8List buildSkinPreviewZip({
  required Uint8List lightPng,
  required Uint8List darkPng,
}) {
  final archive = Archive();
  for (final (name, bytes) in [
    (skinPreviewZipLightPath, lightPng),
    (skinPreviewZipDarkPath, darkPng),
  ]) {
    final file = ArchiveFile.bytes(name, bytes)
      ..lastModTime = skinPreviewZipTimestamp
      ..creationTime = skinPreviewZipTimestamp;
    archive.add(file);
  }
  return Uint8List.fromList(
    ZipEncoder().encodeBytes(
      archive,
      modified: DateTime.fromMillisecondsSinceEpoch(
        skinPreviewZipTimestamp * 1000,
        isUtc: true,
      ),
    ),
  );
}
