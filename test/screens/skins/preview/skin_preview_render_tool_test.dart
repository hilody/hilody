import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/screens/skins/preview/skin_preview_capture.dart';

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
        final rendered = await renderSkinZipPreviewPair(
          bytes,
          view: tester.view,
        );
        final skinDir = Directory('$_outDir/${rendered.id}');
        await skinDir.create(recursive: true);
        await File('${skinDir.path}/seekbar-light.png')
            .writeAsBytes(rendered.light, flush: true);
        await File('${skinDir.path}/seekbar-dark.png')
            .writeAsBytes(rendered.dark, flush: true);
      }
    });
  });
}
