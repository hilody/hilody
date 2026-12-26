import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../playback/data/seek_skin_loader.dart';
import '../../playback/state/seek_skin_providers.dart';
import '../../playback/state/seek_skin_queue.dart';
import '../../plugins/domain/package/lyrics_spec.dart';
import '../../plugins/domain/package/seekbar_assets.dart';
import '../../plugins/state/skins/installed_skin_lyrics_source.dart';

final _log = Logger('lyrics_scene');

/// Width of the strip a scene stands in, along the right edge of the lyrics.
const double lyricsSceneWidth = 168;

/// Opacity of the picture under the words, and the stretch over which it comes
/// to the full colour beside them.
const double lyricsSceneUnder = 0.1;
const double lyricsSceneRamp = 16;

/// The two tiles of a scene, the dimming under the words baked in.
typedef LyricsScenePictures = ({ui.Image rest, ui.Image played});

/// What one baked pair is made of: [under] is the width of the strip that lies
/// under the words, from its left edge. No colour of the theme is in it.
typedef LyricsSceneKey = ({
  LyricsSceneFiles files,
  LyricsScene scene,
  double under,
  double dpr,
});

/// The scenes whose pictures could not be decoded; the lyrics show the list.
final lyricsSceneFailuresProvider =
    NotifierProvider<LyricsSceneFailures, Set<Object>>(LyricsSceneFailures.new);

class LyricsSceneFailures extends Notifier<Set<Object>> {
  @override
  Set<Object> build() => const {};

  void add(Object id) => state = {...state, id};
}

/// Decodes the two pictures of a scene and bakes the dimming into them; null
/// when they cannot be decoded. Disposed with the last lyrics that show them.
final lyricsSceneProvider = FutureProvider.autoDispose
    .family<LyricsScenePictures?, LyricsSceneKey>((ref, key) async {
      if (ref.read(lyricsSceneFailuresProvider).contains(key.files.id)) {
        return null;
      }
      final loader = ref.read(seekSkinLoaderProvider);
      final queue = ref.read(seekSkinQueueProvider);
      var disposed = false;
      ref.onDispose(() => disposed = true);
      bool isCancelled() => disposed;

      LyricsScenePictures? pictures;
      for (var attempt = 0; attempt < 2 && pictures == null; attempt++) {
        try {
          pictures = await queue.run<LyricsScenePictures?>(
            () => decodeLyricsScene(key, loader),
            isCancelled: isCancelled,
          );
        } on TimeoutException {
          // A busy machine: one more try before the scene counts as broken.
          _log.warning('Reading a lyrics scene timed out');
        } on Object catch (e) {
          _log.warning('A lyrics scene failed to decode: ${e.runtimeType}');
          break;
        }
        if (disposed) break;
      }
      if (disposed) {
        pictures?.rest.dispose();
        pictures?.played.dispose();
        return null;
      }
      if (pictures == null) {
        ref.read(lyricsSceneFailuresProvider.notifier).add(key.files.id);
        return null;
      }
      ref.onDispose(() {
        pictures!.rest.dispose();
        pictures.played.dispose();
      });
      return pictures;
    }, retry: (_, _) => null);

/// The two pictures of [key], dimmed; null when a decode timed out. Throws
/// when they cannot be decoded. The caller owns the images.
Future<LyricsScenePictures?> decodeLyricsScene(
  LyricsSceneKey key, [
  SeekSkinLoader loader = const SeekSkinLoader(),
]) async {
  Future<ui.Image?> tile(String path) async {
    final name = assetNameOf(path);
    if (name == null) throw const FormatException('name');
    final bytes = await key.files.read(name);
    if (bytes == null) throw const FormatException('missing');
    final result = await loader.decode(
      name,
      bytes,
      boxWidth: lyricsSceneWidth,
      boxHeight: key.scene.tileHeight,
      dpr: key.dpr,
    );
    return switch (result) {
      SkinImageDecoded(:final image) => image,
      SkinImageRefused(reason: 'timeout') => null,
      SkinImageRefused(:final reason) => throw FormatException(reason),
    };
  }

  final rest = await tile(key.scene.rest);
  if (rest == null) return null;
  ui.Image? played;
  try {
    played = await tile(key.scene.played);
  } finally {
    if (played == null) rest.dispose();
  }
  if (played == null) return null;
  return (rest: _bake(rest, key.under), played: _bake(played, key.under));
}

/// [image], a tile [lyricsSceneWidth] wide, dimmed for its first [under] dp;
/// [image] itself is disposed.
ui.Image _bake(ui.Image image, double under) {
  final scale = image.width / lyricsSceneWidth;
  const dim = ui.Color.fromRGBO(0, 0, 0, lyricsSceneUnder);
  final recorder = ui.PictureRecorder();
  final paint = ui.Paint()..blendMode = ui.BlendMode.dstIn;
  if (under >= lyricsSceneWidth) {
    paint.color = dim;
  } else {
    paint.shader = ui.Gradient.linear(
      ui.Offset(under * scale, 0),
      ui.Offset((under + lyricsSceneRamp) * scale, 0),
      const [dim, ui.Color(0xFF000000)],
    );
  }
  ui.Canvas(recorder)
    ..drawImage(image, ui.Offset.zero, ui.Paint())
    ..drawRect(
      ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      paint,
    );
  final picture = recorder.endRecording();
  final baked = picture.toImageSync(image.width, image.height);
  picture.dispose();
  image.dispose();
  return baked;
}
