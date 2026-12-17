import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../../../foundation/async/serial_chain.dart';
import '../../../library/data/scan/native_cover_import.dart';
import '../../../media/domain/cover_colors.dart';
import '../../../media/domain/cover_files.dart';
import '../../../media/domain/remote_cover_colors.dart';
import '../../../media/domain/remote_covers.dart';
import '../../../media/state/remote_cover_colors_provider.dart';
import '../online_cover_providers.dart';

final _log = Logger('cloud.cover.colors');

/// Extracts [CoverColors] from fetched cloud cover bytes through the app's
/// native cover importer and [RemoteCoverColors] (`CoverMaker.colorsFor`) path
/// so cloud detail pages tint identically to library and plugin detail pages.
final class CloudCoverColors {
  CloudCoverColors({
    required this.importer,
    required this.remoteColors,
    required this.newScratchDir,
    this.timeout = const Duration(seconds: 10),
  });

  final CoverImporter importer;
  final RemoteCoverColors remoteColors;
  final Future<Directory> Function() newScratchDir;
  final Duration timeout;

  final _cache = Expando<Future<CoverColors?>>('cloudCoverColors');
  final _native = SerialChain();

  Future<CoverColors?> colorsOf(Uint8List bytes) {
    if (bytes.isEmpty) return Future<CoverColors?>.value(null);
    return _cache[bytes] ??= _native
        .run(() => _extract(bytes))
        .timeout(timeout, onTimeout: () => null);
  }

  Future<CoverColors?> _extract(Uint8List bytes) async {
    Directory? scratch;
    try {
      scratch = await newScratchDir();
      final source = File(p.join(scratch.path, 'source'));
      await source.writeAsBytes(bytes, flush: true);
      final imported = await importer.import(
        path: source.path,
        outDir: scratch.path,
      );
      final key = imported.key;
      if (key == null || !isCoverKey(key)) return null;
      final files = RemoteCoverFiles(
        thumbPath: p.join(
          scratch.path,
          coverRelativePath(key, CoverSize.thumb),
        ),
        fullPath: p.join(scratch.path, coverRelativePath(key, CoverSize.full)),
        coverKey: key,
      );
      final colors = await remoteColors.colorsOf(files);
      return colors ?? imported.colors;
    } on Object catch (e) {
      _log.warning('cloud cover colours failed (${e.runtimeType})');
      return null;
    } finally {
      if (scratch != null) {
        try {
          if (await scratch.exists()) {
            await scratch.delete(recursive: true);
          }
        } on Object catch (e) {
          _log.fine('cloud cover scratch cleanup failed (${e.runtimeType})');
        }
      }
    }
  }
}

/// Container-scoped native cover colour extractor for fetched cloud covers.
final cloudCoverColorsProvider = Provider<CloudCoverColors>(
  (ref) => CloudCoverColors(
    importer: ref.read(onlineCoverImporterProvider),
    remoteColors: ref.read(remoteCoverColorsSourceProvider),
    newScratchDir: () => Directory.systemTemp.createTemp('hilody-cloud-tint-'),
  ),
);

/// Extracts [CoverColors] for fetched cloud cover bytes via
/// [cloudCoverColorsProvider].
final cloudCoverBytesColorsProvider = FutureProvider.autoDispose
    .family<CoverColors?, Uint8List>(
      (ref, bytes) => ref.read(cloudCoverColorsProvider).colorsOf(bytes),
      retry: (_, _) => null,
    );
