import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

import '../../../foundation/result.dart';
import '../package/image_header.dart';
import '../package/package_limits.dart';
import '../package/package_problem.dart';
import '../package/seekbar_assets.dart';
import '../package/skin_warning.dart';
import '../package/zip_reader.dart';
import 'skin_limits.dart';
import 'skin_manifest.dart';
import 'skin_manifest_parser.dart';
import 'skin_package.dart';

/// Reads a skin zip entirely in memory: safe unpack, `skin.json` lenient
/// parse with warnings, referenced seekbar assets inflated and header/Lottie
/// checked, preview images inflated and header checked (non-blocking), and
/// SHA-256 of the zip.
///
/// Pure and synchronous; callers run it in `Isolate.run` when on the UI
/// isolate.
Result<SkinPackage, PackageProblem> readSkinPackage(Uint8List bytes) {
  try {
    return Ok(_read(bytes));
  } on PackageProblemError catch (e) {
    return Err(e.problem);
  }
}

SkinPackage _read(Uint8List bytes) {
  final contents = readSkinZip(bytes);
  final String manifestText;
  try {
    manifestText = utf8.decode(contents.manifest);
  } on FormatException {
    throw const PackageProblemError(InvalidManifest('skin.json'));
  }
  final parsed = switch (parseSkinManifestBytes(contents.manifest)) {
    Ok(:final value) => value,
    Err(:final error) => throw PackageProblemError(error),
  };
  final manifest = parsed.manifest;
  final warnings = SkinWarningCollector()..addAll(parsed.warnings);

  // Referenced seekbar assets are required and must pass header/Lottie checks.
  final assets = <String, Uint8List>{};
  for (final path in referencedAssets(manifest.seekbar)) {
    final name = assetNameOf(path);
    final entry = name == null ? null : contents.assetHeaders[name];
    if (name == null || entry == null) {
      throw PackageProblemError(MissingAsset(path));
    }
    assets[name] = entry.inflate(assetByteCap(name));
  }
  checkSeekbarAssets(manifest.seekbar, assets);

  // Preview images are validated non-fatally: wrong dimensions warn and keep;
  // missing/corrupt/oversized warn and fall back to an empty tile.
  final (:preview, :previewBytesTotal) = _readSeekbarPreviews(
    manifest.seekbarPreview,
    contents.previewHeaders,
    warnings,
  );

  var unpacked = contents.manifest.length + previewBytesTotal;
  for (final data in assets.values) {
    unpacked += data.length;
  }
  if (unpacked > maxSeekbarUnpackedBytes) {
    throw const PackageProblemError(PackageTooLarge());
  }

  return SkinPackage(
    manifestBytes: contents.manifest,
    manifestText: manifestText,
    manifest: manifest,
    assets: Map.unmodifiable(assets),
    seekbarPreview: preview,
    warnings: warnings.build(),
    sha256: crypto.sha256.convert(bytes).toString(),
    size: bytes.length,
  );
}

({SkinPreviewImages preview, int previewBytesTotal}) _readSeekbarPreviews(
  SkinPreviewPaths paths,
  Map<String, ZipAssetEntry> previewHeaders,
  SkinWarningCollector warnings,
) {
  if (paths.isSinglePath && paths.light != null) {
    final bytes = _readOnePreview(
      paths.light!,
      'preview.seekbar',
      previewHeaders,
      warnings,
    );
    return (
      preview: SkinPreviewImages(light: bytes, dark: bytes),
      previewBytesTotal: bytes?.length ?? 0,
    );
  }
  final cache = <String, Uint8List?>{};
  Uint8List? load(String? relPath, String warnPath) {
    if (relPath == null) return null;
    if (cache.containsKey(relPath)) return cache[relPath];
    final bytes = _readOnePreview(relPath, warnPath, previewHeaders, warnings);
    cache[relPath] = bytes;
    return bytes;
  }

  final light = load(paths.light, 'preview.seekbar.light');
  final dark = load(paths.dark, 'preview.seekbar.dark');
  var total = 0;
  for (final data in cache.values) {
    if (data != null) total += data.length;
  }
  return (
    preview: SkinPreviewImages(light: light, dark: dark),
    previewBytesTotal: total,
  );
}

Uint8List? _readOnePreview(
  String relPath,
  String warnPath,
  Map<String, ZipAssetEntry> previewHeaders,
  SkinWarningCollector warnings,
) {
  final entry = previewHeaders[relPath];
  if (entry == null) {
    warnings.add(
      SkinWarning(
        path: warnPath,
        problem: SkinWarningProblem.previewNotFound,
        fallback: SkinWarningFallback.emptyPreview,
      ),
    );
    return null;
  }
  final Uint8List data;
  try {
    data = entry.inflate(maxSkinPreviewBytes);
  } on PackageProblemError catch (e) {
    warnings.add(
      e.problem is PackageTooLarge
          ? SkinWarning(
              path: warnPath,
              problem: SkinWarningProblem.previewTooLarge,
              limit: maxSkinPreviewBytes,
              fallback: SkinWarningFallback.emptyPreview,
            )
          : SkinWarning(
              path: warnPath,
              problem: SkinWarningProblem.previewUnreadable,
              fallback: SkinWarningFallback.emptyPreview,
            ),
    );
    return null;
  }
  final fileName = relPath.split('/').last;
  final header = readImageHeader(fileName, data);
  if (header.problem != null) {
    final problem = switch (header.problem!) {
      ImageProblem.format => SkinWarningProblem.previewInvalidFormat,
      ImageProblem.animated => SkinWarningProblem.previewAnimated,
      ImageProblem.extension => SkinWarningProblem.previewWrongExtension,
      ImageProblem.size => SkinWarningProblem.previewDimensionsTooLarge,
      _ => SkinWarningProblem.previewInvalidFormat,
    };
    warnings.add(
      SkinWarning(
        path: warnPath,
        problem: problem,
        width: problem == SkinWarningProblem.previewDimensionsTooLarge
            ? header.width
            : null,
        height: problem == SkinWarningProblem.previewDimensionsTooLarge
            ? header.height
            : null,
        limit: problem == SkinWarningProblem.previewDimensionsTooLarge
            ? maxSkinPreviewSide
            : null,
        fallback: SkinWarningFallback.emptyPreview,
      ),
    );
    return null;
  }
  if (header.width != seekbarPreviewWidth ||
      header.height != seekbarPreviewHeight) {
    warnings.add(
      SkinWarning(
        path: warnPath,
        problem: SkinWarningProblem.previewUnexpectedDimensions,
        width: header.width,
        height: header.height,
        expectedWidth: seekbarPreviewWidth,
        expectedHeight: seekbarPreviewHeight,
        fallback: SkinWarningFallback.centerCropped,
      ),
    );
  }
  return data;
}
