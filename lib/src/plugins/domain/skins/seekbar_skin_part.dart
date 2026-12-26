import 'dart:typed_data';

import '../package/json_read.dart';
import '../package/seekbar_assets.dart';
import '../package/seekbar_spec.dart';
import '../package/seekbar_spec_read.dart';
import '../package/skin_warning.dart';
import 'skin_part.dart';

/// The seek bar (`seekbar`): the block is a [SeekbarSpec].
class SeekbarSkinPart extends SkinPart {
  const SeekbarSkinPart();

  @override
  String get name => 'seekbar';

  @override
  bool get isDrawable => true;

  @override
  bool get dropsWhenBroken => false;

  @override
  SeekbarSpec read(Object? raw, void Function(SkinWarning) onWarning) {
    final block = asObject(raw);
    if (block == null) invalid(name);
    return readSeekbarSpec(block, strict: false, onWarning: onWarning);
  }

  @override
  Set<String> assetsOf(SeekbarSpec spec) => referencedAssets(spec);

  @override
  void checkAssets(SeekbarSpec spec, Map<String, Uint8List> assets) =>
      checkSeekbarAssets(spec, assets);

  @override
  Iterable<SkinDecodeItem> decodeItems(SeekbarSpec spec) {
    final track = spec.track;
    return [
      if (track is SceneTrack)
        for (final path in [track.rest, track.played])
          (path: path, frames: 1, lottie: null),
      ?switch (spec.thumb) {
        SpriteThumb(:final image, :final frames) => (
          path: image,
          frames: frames,
          lottie: null,
        ),
        final LottieThumb thumb => (
          path: thumb.lottie,
          frames: 1,
          lottie: thumb,
        ),
        null => null,
      },
      if (spec.emitter case final emitter?)
        (path: emitter.image, frames: 1, lottie: null),
    ];
  }
}
