import 'dart:typed_data';

import 'image_header.dart';
import 'lottie_rules.dart';
import 'package_limits.dart' show assetFileName;
import 'package_problem.dart';
import 'seekbar_spec.dart';

/// The bare file name of a package path `assets/<name>`, or null when [path]
/// is not one.
String? assetNameOf(String path) {
  if (!path.startsWith('assets/')) return null;
  final name = path.substring(7);
  return assetFileName.hasMatch(name) ? name : null;
}

/// Every `assets/` path [spec] names, each once, in spec order.
Set<String> referencedAssets(SeekbarSpec spec) {
  final thumb = spec.thumb;
  final track = spec.track;
  return {
    if (track is SceneTrack) ...[track.rest, track.played],
    ?switch (thumb) {
      SpriteThumb(:final image) => image,
      LottieThumb(:final lottie) => lottie,
      null => null,
    },
    ?spec.emitter?.image,
  };
}

/// The first Lottie rule [thumb]'s file [bytes] breaks, or null.
String? lottieProblemOf(LottieThumb thumb, Uint8List bytes) => checkLottie(
  bytes,
  recolor: thumb.recolor.keys,
  pausedFrame: thumb.pausedFrame,
);

/// Checks the images [spec] names by header only (never decoded): format,
/// extension, size, that a sprite's width divides by its frame count, and that
/// the two pictures of a scene have the same pixel size.
/// Throws [PackageProblemError] naming the asset.
void checkSeekbarAssets(SeekbarSpec spec, Map<String, Uint8List> assets) {
  for (final path in referencedAssets(spec)) {
    final name = assetNameOf(path);
    final data = name == null ? null : assets[name];
    if (name == null || data == null) {
      throw PackageProblemError(MissingAsset(path));
    }
    if (name.endsWith('.json')) {
      final thumb = spec.thumb;
      final problem = thumb is LottieThumb && thumb.lottie == path
          ? lottieProblemOf(thumb, data)
          : null;
      if (problem != null) {
        throw PackageProblemError(InvalidAsset(path, problem));
      }
      continue;
    }
    final header = readImageHeader(name, data);
    if (header.problem != null) {
      throw PackageProblemError(
        header.problem == ImageProblem.size
            ? InvalidAsset(
                path,
                ImageProblem.size,
                width: header.width,
                height: header.height,
              )
            : InvalidAsset(path, header.problem!),
      );
    }
    final thumb = spec.thumb;
    if (thumb is SpriteThumb &&
        thumb.image == path &&
        header.width % thumb.frames != 0) {
      throw PackageProblemError(InvalidAsset(path, 'frames'));
    }
  }
  final track = spec.track;
  if (track is SceneTrack) {
    // Both passed the header check in the loop above.
    ImageHeader of(String path) {
      final name = assetNameOf(path)!;
      return readImageHeader(name, assets[name]!);
    }

    final rest = of(track.rest);
    final played = of(track.played);
    if (rest.width != played.width || rest.height != played.height) {
      throw PackageProblemError(InvalidAsset(track.played, 'pair'));
    }
  }
}
