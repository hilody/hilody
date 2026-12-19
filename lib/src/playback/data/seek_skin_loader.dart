import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';

import '../../plugins/domain/package/image_header.dart';
import '../../plugins/domain/package/lottie_rules.dart';
import '../../plugins/domain/package/seekbar_spec.dart' show LottieThumb;

final _log = Logger('seek_skin');

/// Decodes at most this many times the logical size of the box a skin image
/// is drawn in (device pixels, capped), so a 2048 px sprite never becomes a
/// 2048 px texture for a 24 dp thumb.
const double maxSkinDecodeScale = 3;

/// How long a decode may take before the caller stops waiting. This only
/// unsticks a future that never completes: work already running cannot be
/// stopped, it is bounded by the header caps checked before the decode.
const Duration skinDecodeTimeBox = Duration(seconds: 2);

/// Opens a codec for [bytes] decoded at the given size; `ui.instantiateImageCodec`
/// in the app, replaced in tests.
typedef SkinCodecFactory = Future<ui.Codec> Function(
  Uint8List bytes, {
  int? targetWidth,
  int? targetHeight,
});

/// Parses canonical Lottie JSON bytes into a thumb; [KLottieThumb.decode] in
/// the app, replaced in tests.
typedef SkinLottieDecoder = Future<KLottieThumb?> Function(
  Uint8List bytes, {
  Duration timeout,
});

/// The outcome of decoding one skin image: an image, or why there is none.
sealed class SkinImageResult {
  const SkinImageResult();
}

final class SkinImageDecoded extends SkinImageResult {
  const SkinImageDecoded(this.image);

  /// Owned by the receiver, who disposes it exactly once.
  final ui.Image image;
}

final class SkinImageRefused extends SkinImageResult {
  const SkinImageRefused(this.reason);

  /// One of `format`, `animated`, `extension`, `size` (header), `frames`
  /// (more than one frame at decode), `timeout`, `decode`.
  final String reason;
}

/// The outcome of loading a Lottie thumb: the animation, or why there is none.
sealed class SkinLottieResult {
  const SkinLottieResult();
}

final class SkinLottieDecoded extends SkinLottieResult {
  const SkinLottieDecoded(this.thumb);

  /// Parsed, with the default thumb settings; the mapping applies the
  /// plugin's with `KLottieThumb.configured`.
  final KLottieThumb thumb;
}

final class SkinLottieRefused extends SkinLottieResult {
  const SkinLottieRefused(this.reason);

  /// A `LottieProblem` value, or `timeout` / `decode` from the parser.
  final String reason;
}

/// Decodes the images and Lottie thumbs a seek bar skin ships.
class SeekSkinLoader {
  const SeekSkinLoader({
    this.codecFactory = _instantiate,
    this.lottieDecoder = KLottieThumb.decode,
    this.timeBox = skinDecodeTimeBox,
  });

  final SkinCodecFactory codecFactory;
  final SkinLottieDecoder lottieDecoder;
  final Duration timeBox;

  static Future<ui.Codec> _instantiate(
    Uint8List bytes, {
    int? targetWidth,
    int? targetHeight,
  }) => ui.instantiateImageCodec(
    bytes,
    targetWidth: targetWidth,
    targetHeight: targetHeight,
  );

  /// Decodes the image [name] (`t.png`) for a box of [boxWidth] x [boxHeight]
  /// dp at [dpr]. A sprite strip of [frames] equal frames is sized so every
  /// frame fits the box (the strip stays divisible by [frames]). Header caps
  /// are checked again here, a multi-frame image is refused, and a failure
  /// is a value, never a throw.
  Future<SkinImageResult> decode(
    String name,
    Uint8List bytes, {
    required double boxWidth,
    required double boxHeight,
    required double dpr,
    int frames = 1,
  }) async {
    final header = readImageHeader(name, bytes);
    final problem = header.problem;
    if (problem != null) return SkinImageRefused(problem);
    if (frames < 1 || header.width % frames != 0) {
      return const SkinImageRefused(ImageProblem.size);
    }
    final work = _decode(bytes, header, boxWidth, boxHeight, dpr, frames);
    try {
      return await work.timeout(timeBox);
    } on TimeoutException {
      // The decode may still finish: its image must not leak.
      unawaited(
        work.then((late) {
          if (late is SkinImageDecoded) late.image.dispose();
        }, onError: (Object _) {}),
      );
      _log.warning('Decoding a skin image timed out');
      return const SkinImageRefused('timeout');
    }
  }

  /// Loads the Lottie file [bytes] of [thumb]. The install rules run again
  /// here, off the UI isolate (they are pure Dart), before the parser sees
  /// anything: a package installed before a rule existed cannot reach the
  /// renderer with a repeater or a parent cycle. The parser gets only the
  /// canonical bytes of the tree that was checked, never [bytes] (a duplicate
  /// key would read differently there). A failing file gives a refusal (the
  /// skin is drawn without the thumb), never a throw.
  ///
  /// The parse itself stays on the UI isolate: the package builds `dart:ui`
  /// values while parsing.
  Future<SkinLottieResult> decodeLottie(
    LottieThumb thumb,
    Uint8List bytes,
  ) async {
    final names = thumb.recolor.keys.toList();
    final paused = thumb.pausedFrame;
    final LottieChecked checked;
    try {
      checked = await Isolate.run(
        () => checkLottieFull(bytes, recolor: names, pausedFrame: paused),
      );
    } on Object catch (e) {
      _log.warning('Checking a Lottie thumb failed: ${e.runtimeType}');
      return const SkinLottieRefused('decode');
    }
    final problem = checked.problem;
    if (problem != null) {
      _log.warning('A Lottie thumb breaks a rule: $problem');
      return SkinLottieRefused(problem);
    }
    final KLottieThumb? parsed;
    try {
      parsed = await lottieDecoder(checked.canonical!, timeout: timeBox);
    } on TimeoutException {
      _log.warning('Decoding a Lottie thumb timed out');
      return const SkinLottieRefused('timeout');
    } on Object catch (e) {
      _log.warning('Decoding a Lottie thumb failed: ${e.runtimeType}');
      return const SkinLottieRefused('decode');
    }
    if (parsed == null) return const SkinLottieRefused('decode');
    return SkinLottieDecoded(parsed);
  }

  Future<SkinImageResult> _decode(
    Uint8List bytes,
    ImageHeader header,
    double boxWidth,
    double boxHeight,
    double dpr,
    int frames,
  ) async {
    final (width, height) = decodeSizeFor(
      header.width,
      header.height,
      frames: frames,
      boxWidth: boxWidth,
      boxHeight: boxHeight,
      dpr: dpr,
    );
    ui.Codec? codec;
    try {
      codec = await codecFactory(
        bytes,
        targetWidth: width,
        targetHeight: height,
      );
      if (codec.frameCount != 1) return const SkinImageRefused('frames');
      final frame = await codec.getNextFrame();
      return SkinImageDecoded(frame.image);
    } on Object catch (e) {
      _log.warning('Decoding a skin image failed: ${e.runtimeType}');
      return const SkinImageRefused('decode');
    } finally {
      codec?.dispose();
    }
  }
}

/// The pixel size to decode an image of [imageWidth] x [imageHeight] at: each
/// of its [frames] frames at most [maxSkinDecodeScale] x the box at [dpr]
/// (itself capped at 3), never larger than the image. The width stays a
/// multiple of [frames].
(int, int) decodeSizeFor(
  int imageWidth,
  int imageHeight, {
  required int frames,
  required double boxWidth,
  required double boxHeight,
  required double dpr,
}) {
  final k = dpr.clamp(1.0, maxSkinDecodeScale);
  final frameWidth = imageWidth / frames;
  final scale = [
    1.0,
    boxWidth * k / frameWidth,
    boxHeight * k / imageHeight,
  ].reduce((a, b) => a < b ? a : b);
  final width = (frameWidth * scale).round().clamp(1, imageWidth ~/ frames);
  final height = (imageHeight * scale).round().clamp(1, imageHeight);
  return (width * frames, height);
}
