import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../playback/data/seek_skin_loader.dart';
import '../../playback/state/seek_skin_providers.dart';
import '../../playback/state/seek_skin_queue.dart';
import '../../plugins/domain/package/seekbar_assets.dart';
import '../../plugins/state/skins/installed_skin_lyrics_source.dart';
import 'lyrics_scene_provider.dart';

final _log = Logger('lyrics_code_art');

/// The box a picture of a `code` skin is drawn in, in dp.
const double codeArtBox = 24;

/// One picture of a skin and the box it is drawn in, in dp. [full] decodes it
/// at its own size, for a picture cut by pixels.
typedef LyricsArtRequest = ({
  String path,
  double width,
  double height,
  bool full,
});

/// The pictures to decode, compared by what they hold so a key is one.
@immutable
class LyricsArtList {
  const LyricsArtList(this.requests);

  final List<LyricsArtRequest> requests;

  @override
  bool operator ==(Object other) =>
      other is LyricsArtList && listEquals(other.requests, requests);

  @override
  int get hashCode => Object.hashAll(requests);
}

/// The pictures of one skin. [strict]: the style cannot be drawn without any of
/// them, so one that does not decode drops the skin for the built-in style.
typedef LyricsArtKey = ({
  LyricsSceneFiles files,
  LyricsArtList art,
  double dpr,
  bool strict,
});

/// The pictures by their path; one that does not decode is missing. Disposed
/// with the last lyrics that show them.
final lyricsCodeArtProvider = FutureProvider.autoDispose
    .family<Map<String, ui.Image>, LyricsArtKey>((ref, key) async {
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
      final slow = ref.read(lyricsSkinSlowProvider.notifier);
      for (final request in key.art.requests) {
        final ui.Image? image;
        try {
          image = await queue.run<ui.Image?>(
            () => decodeLyricsArt(key.files, request, key.dpr, loader),
            isCancelled: () => disposed,
          );
        } on TimeoutException {
          _log.warning('Reading a picture of a lyrics skin timed out');
          if (!disposed) {
            slow.add(key.files.id);
            lyricsSkinRetryOnNewViewer(ref);
          }
          rethrow;
        }
        if (disposed) {
          image?.dispose();
          break;
        }
        if (image != null) {
          held[request.path] = image;
        } else if (key.strict) {
          ref.read(lyricsSceneFailuresProvider.notifier).add(key.files.id);
          break;
        }
      }
      if (!disposed) slow.remove(key.files.id);
      return Map.of(held);
    }, retry: lyricsSkinRetry);

/// The picture of [request], or null when it cannot be decoded; throws
/// [TimeoutException] when it was not read in time. The caller owns it.
Future<ui.Image?> decodeLyricsArt(
  LyricsSceneFiles files,
  LyricsArtRequest request,
  double dpr, [
  SeekSkinLoader loader = const SeekSkinLoader(),
]) async {
  try {
    final name = assetNameOf(request.path);
    final bytes = name == null ? null : await files.read(name);
    if (bytes == null) return null;
    final result = await loader.decode(
      name!,
      bytes,
      boxWidth: request.width,
      boxHeight: request.height,
      dpr: request.full ? 1 : dpr,
    );
    if (result case SkinImageRefused(reason: 'timeout')) {
      throw TimeoutException('decode');
    }
    return result is SkinImageDecoded ? result.image : null;
  } on TimeoutException {
    rethrow;
  } on Object catch (e) {
    _log.warning('A picture of a lyrics skin failed: ${e.runtimeType}');
    return null;
  }
}
