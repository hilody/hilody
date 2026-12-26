import 'dart:async';
import 'dart:math' as math;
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

  void remove(Object id) {
    if (state.contains(id)) state = {...state}..remove(id);
  }
}

/// The skins whose pictures a busy machine has not read in time: they are
/// still loading, not broken.
final lyricsSkinSlowProvider =
    NotifierProvider<LyricsSceneFailures, Set<Object>>(LyricsSceneFailures.new);

/// Tried again after a timeout, later each time, for as long as some lyrics
/// show the skin: the timer goes with the provider, and opening the lyrics
/// anew tries at once.
Duration? lyricsSkinRetry(int count, Object error) => error is TimeoutException
    ? Duration(seconds: 10 << math.min(count, 5))
    : null;

/// For a provider waiting for [lyricsSkinRetry]: lyrics that start to show the
/// skin while others still hold it must not wait for the timer. The next build
/// drops this listener, so more of them arriving then read nothing again.
void lyricsSkinRetryOnNewViewer(Ref ref) {
  ref.onAddListener(
    () => scheduleMicrotask(() {
      if (ref.mounted) ref.invalidateSelf();
    }),
  );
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
      final slow = ref.read(lyricsSkinSlowProvider.notifier);

      LyricsScenePictures? pictures;
      try {
        pictures = await queue.run<LyricsScenePictures?>(
          () => decodeLyricsScene(key, loader),
          isCancelled: () => disposed,
        );
        // Null from a job that ran: the decode timed out.
        if (pictures == null && !disposed) throw TimeoutException('decode');
      } on TimeoutException {
        _log.warning('Reading a lyrics scene timed out');
        if (!disposed) {
          slow.add(key.files.id);
          lyricsSkinRetryOnNewViewer(ref);
        }
        rethrow;
      } on Object catch (e) {
        _log.warning('A lyrics scene failed to decode: ${e.runtimeType}');
      }
      if (disposed) {
        pictures?.rest.dispose();
        pictures?.played.dispose();
        return null;
      }
      slow.remove(key.files.id);
      if (pictures == null) {
        ref.read(lyricsSceneFailuresProvider.notifier).add(key.files.id);
        return null;
      }
      ref.onDispose(() {
        pictures!.rest.dispose();
        pictures.played.dispose();
      });
      return pictures;
    }, retry: lyricsSkinRetry);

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
