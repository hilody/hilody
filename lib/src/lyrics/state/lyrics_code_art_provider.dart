import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../playback/data/seek_skin_loader.dart';
import '../../playback/state/seek_skin_providers.dart';
import '../../playback/state/seek_skin_queue.dart';
import '../../plugins/domain/package/seekbar_assets.dart';
import '../../plugins/state/skins/installed_skin_lyrics_source.dart';

final _log = Logger('lyrics_code_art');

/// The box a picture of a `code` skin is drawn in, in dp.
const double codeArtBox = 24;

/// The pictures of one skin: [paths] joined by line breaks, so the key has a
/// value.
typedef LyricsCodeArtKey = ({LyricsSceneFiles files, String paths, double dpr});

/// The pictures by their path; one that does not decode is missing. Disposed
/// with the last lyrics that show them.
final lyricsCodeArtProvider = FutureProvider.autoDispose
    .family<Map<String, ui.Image>, LyricsCodeArtKey>((ref, key) async {
      final loader = ref.read(seekSkinLoaderProvider);
      final queue = ref.read(seekSkinQueueProvider);
      var disposed = false;
      final held = <String, ui.Image>{};
      ref.onDispose(() {
        disposed = true;
        for (final image in held.values) {
          image.dispose();
        }
      });
      for (final path in key.paths.split('\n')) {
        final image = await queue.run<ui.Image?>(
          () => decodeLyricsCodeArt(key.files, path, key.dpr, loader),
          isCancelled: () => disposed,
        );
        if (disposed) {
          image?.dispose();
          break;
        }
        if (image != null) held[path] = image;
      }
      return Map.of(held);
    }, retry: (_, _) => null);

/// The picture at [path], or null. The caller owns it.
Future<ui.Image?> decodeLyricsCodeArt(
  LyricsSceneFiles files,
  String path,
  double dpr, [
  SeekSkinLoader loader = const SeekSkinLoader(),
]) async {
  try {
    final name = assetNameOf(path);
    final bytes = name == null ? null : await files.read(name);
    if (bytes == null) return null;
    final result = await loader.decode(
      name!,
      bytes,
      boxWidth: codeArtBox,
      boxHeight: codeArtBox,
      dpr: dpr,
    );
    return result is SkinImageDecoded ? result.image : null;
  } on Object catch (e) {
    _log.warning('A picture of a lyrics skin failed: ${e.runtimeType}');
    return null;
  }
}
