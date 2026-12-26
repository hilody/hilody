import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/domain/package/package_problem.dart';
import 'package:hilody/src/plugins/domain/skins/skin_package_reader.dart';
import 'package:hilody/src/screens/skins/parts/skin_part_screen.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_capture.dart';
import 'package:hilody/src/screens/skins/state/skin_preview_view_provider.dart';

const _outDir = String.fromEnvironment('SKIN_PREVIEW_OUT');
const _manifestPath = String.fromEnvironment('SKIN_PREVIEW_MANIFEST');
const _zipsCsv = String.fromEnvironment('SKIN_PREVIEW_ZIPS');

List<String> _resolveZipPaths() {
  final paths = <String>[];
  if (_manifestPath.isNotEmpty) {
    final file = File(_manifestPath);
    if (!file.existsSync()) {
      throw StateError('Manifest file not found: $_manifestPath');
    }
    for (final line in file.readAsLinesSync()) {
      final trimmed = line.trim();
      if (trimmed.isNotEmpty) paths.add(trimmed);
    }
  }
  if (_zipsCsv.isNotEmpty) {
    for (final part in _zipsCsv.split(',')) {
      final trimmed = part.trim();
      if (trimmed.isNotEmpty) paths.add(trimmed);
    }
  }
  return paths;
}

void main() {
  testWidgets('render skin preview PNGs from zip packages', (tester) async {
    if (_outDir.isEmpty && _manifestPath.isEmpty && _zipsCsv.isEmpty) {
      return;
    }
    if (_outDir.isEmpty) {
      fail('SKIN_PREVIEW_OUT dart-define is required');
    }
    final zipPaths = _resolveZipPaths();
    if (zipPaths.isEmpty) {
      fail('No input skin .zip files provided');
    }

    await tester.runAsync(() async {
      for (final zipPath in zipPaths) {
        final file = File(zipPath);
        if (!file.existsSync()) {
          throw StateError('Skin zip not found: $zipPath');
        }
        final bytes = await file.readAsBytes();
        final package = switch (readSkinPackage(bytes)) {
          Ok(:final value) => value,
          Err(:final error) => throw PackageProblemError(error),
        };
        final manifest = package.manifest;
        // One light and one dark picture for every part of the package.
        final pictures = {
          if (manifest.seekbar != null)
            'seekbar': await renderSkinPackagePreviewPair(
              package,
              view: tester.view,
            ),
          for (final part in skinPartScreens)
            if (part.previewOf(manifest, heldSceneFiles(package))
                case final preview?)
              preview.part: await preview.capture(tester.view),
        };
        final skinDir = Directory('$_outDir/${manifest.id}');
        await skinDir.create(recursive: true);
        for (final MapEntry(key: part, value: pair) in pictures.entries) {
          await File('${skinDir.path}/$part-light.png')
              .writeAsBytes(pair.light, flush: true);
          await File('${skinDir.path}/$part-dark.png')
              .writeAsBytes(pair.dark, flush: true);
        }
      }
    });
  });
}
