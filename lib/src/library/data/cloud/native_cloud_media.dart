import 'dart:io';
import 'dart:typed_data';

import '../../../database/database.dart';
import '../../../media/domain/cover_colors.dart' as media;
import '../../domain/scan/tag_read.dart';
import '../scan/native_cover_maker.dart';
import '../scan/native_tag_reader.dart';

/// The fallback byte callbacks use the same path-based native readers as
/// local scans. Range readers normally go through EnrichRunner.ranged directly.
class NativeCloudMedia {
  const NativeCloudMedia(
    this.cache, {
    this.db,
    this.coverMaker = const RustCoverMaker(),
  });
  final Directory cache;
  final AppDatabase? db;
  final CoverMaker coverMaker;

  Future<T> _temporary<T>(Future<T> Function(Directory) run) async {
    final dir = await cache.createTemp('cloud-');
    try {
      return await run(dir);
    } finally {
      await dir.delete(recursive: true);
    }
  }

  Future<TagRead> decode(String locator, Uint8List bytes) => _temporary((
    dir,
  ) async {
    final suffix =
        RegExp(r'\.[a-zA-Z0-9]{1,8}$').firstMatch(locator)?.group(0) ?? '';
    final file = await File('${dir.path}/track$suffix').writeAsBytes(bytes);
    final result = (await const RustTagReader().read([file.path])).single;
    return TagRead(path: locator, fields: result.fields, error: result.error);
  });

  Future<String> saveCover(Uint8List bytes) => _temporary((dir) async {
    final ext = bytes.isNotEmpty && bytes.first == 0x89 ? 'png' : 'jpg';
    await File('${dir.path}/cover.$ext').writeAsBytes(bytes);
    final track = await File('${dir.path}/track.mp3').create();
    final results = await coverMaker.extract(
      cacheDir: cache.path,
      items: [(trackId: 0, path: track.path)],
      sidecars: true,
    );
    final result = results.single;
    final key = result.key ?? (throw const FormatException('Invalid cover'));
    final database = db;
    final colors = result.colors;
    if (database != null &&
        key.isNotEmpty &&
        colors != null &&
        colors.palette.isNotEmpty) {
      await upsertCoverColors(
        database,
        coverKey: key,
        seed: colors.seed,
        colors: colors.palette,
        version: media.coverColorsVersion,
        now: DateTime.now().millisecondsSinceEpoch,
      );
    }
    return key;
  });
}
