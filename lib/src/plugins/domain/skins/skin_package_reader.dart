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
  var manifest = parsed.manifest;

  // Referenced assets are required and must pass header/Lottie checks.
  final assets = <String, Uint8List>{};
  final dropped = <String>{};
  for (final MapEntry(key: part, value: entry) in manifest.parts.entries) {
    final found = <String, Uint8List>{};
    try {
      for (final path in entry.part.assetsOf(entry.spec)) {
        final name = assetNameOf(path);
        final header = name == null ? null : contents.assetHeaders[name];
        if (name == null || header == null) {
          throw PackageProblemError(MissingAsset(path));
        }
        found[name] = header.inflate(assetByteCap(name));
      }
      entry.part.checkAssets(entry.spec, found);
    } on PackageProblemError {
      // Left out only while another part remains to install.
      if (!entry.part.dropsWhenBroken ||
          manifest.parts.length - dropped.length == 1) {
        rethrow;
      }
      dropped.add(part);
      continue;
    }
    assets.addAll(found);
  }
  var found = parsed.warnings;
  if (dropped.isNotEmpty) {
    manifest = manifest.without(dropped);
    // A part left out reports one line, not what was wrong inside it.
    final kept = SkinWarningCollector()..addAll(parsed.outsideParts);
    for (final entry in manifest.parts.values) {
      kept.addAll(entry.warnings);
    }
    for (final part in dropped) {
      kept.add(droppedSkinPart(part));
    }
    found = kept.build();
  }
  final warnings = SkinWarningCollector()..addAll(found);

  // Preview images are validated non-fatally: wrong dimensions warn and keep;
  // missing/corrupt/oversized warn and fall back to an empty tile.
  final previews = <String, SkinPreviewImages>{};
  final cache = <String, Uint8List?>{};
  for (final MapEntry(key: part, value: entry) in manifest.parts.entries) {
    previews[part] = _readPreviews(
      part,
      entry.preview,
      cache,
      contents.previewHeaders,
      warnings,
    );
  }

  var unpacked = contents.manifest.length;
  for (final data in assets.values) {
    unpacked += data.length;
  }
  for (final data in cache.values) {
    unpacked += data?.length ?? 0;
  }
  if (unpacked > maxSeekbarUnpackedBytes) {
    throw const PackageProblemError(PackageTooLarge());
  }

  return SkinPackage(
    manifestBytes: contents.manifest,
    manifestText: manifestText,
    manifest: manifest,
    assets: Map.unmodifiable(assets),
    previews: Map.unmodifiable(previews),
    warnings: warnings.build(),
    sha256: crypto.sha256.convert(bytes).toString(),
    size: bytes.length,
  );
}

/// The pictures of one part. [cache] holds what was already read, by path, so
/// a file two keys name is read and counted once.
SkinPreviewImages _readPreviews(
  String part,
  SkinPreviewPaths paths,
  Map<String, Uint8List?> cache,
  Map<String, ZipAssetEntry> previewHeaders,
  SkinWarningCollector warnings,
) {
  Uint8List? load(String? relPath, String warnPath) {
    if (relPath == null) return null;
    if (cache.containsKey(relPath)) return cache[relPath];
    final bytes = _readOnePreview(relPath, warnPath, previewHeaders, warnings);
    cache[relPath] = bytes;
    return bytes;
  }

  if (paths.isSinglePath) {
    final bytes = load(paths.light, 'preview.$part');
    return SkinPreviewImages(light: bytes, dark: bytes);
  }
  return SkinPreviewImages(
    light: load(paths.light, 'preview.$part.light'),
    dark: load(paths.dark, 'preview.$part.dark'),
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
