import 'dart:io';
import 'dart:typed_data';

import '../../domain/scan/tag_read.dart';
import '../scan/native_cover_maker.dart';
import '../scan/native_tag_reader.dart';

/// The fallback byte callbacks use the same path-based native readers as
/// local scans. WebDAV normally goes through EnrichRunner.webDav directly.
class NativeCloudMedia {
  const NativeCloudMedia(this.cache);
  final Directory cache;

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
    final result = await const RustCoverMaker().extract(
      cacheDir: cache.path,
      items: [(trackId: 0, path: track.path)],
      sidecars: true,
    );
    return result.single.key ?? (throw const FormatException('Invalid cover'));
  });
}
