import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';

import '../../domain/package/image_header.dart';
import '../../domain/package/lottie_rules.dart';
import '../../domain/package/seekbar_assets.dart';
import '../../domain/package/seekbar_spec.dart';
import '../../domain/skins/skin_install_rules.dart';
import '../../domain/skins/skin_package.dart';

final _log = Logger('skin_decode');

/// Time box for decoding one image or Lottie asset during install (D7).
const Duration skinInstallDecodeTimeBox = Duration(seconds: 2);

typedef SkinInstallCodecFactory = Future<ui.Codec> Function(
  Uint8List bytes, {
  int? targetWidth,
  int? targetHeight,
});

typedef SkinInstallLottieDecoder = Future<KLottieThumb?> Function(
  Uint8List bytes, {
  Duration timeout,
});

/// SKINDEC at install time (D7): decodes every referenced image and Lottie
/// asset in a [SkinPackage] once before install/update succeeds. Any failure
/// refuses the install with a [SkinDecodeProblem] naming the failing asset.
class FlutterSkinAssetDecoder implements SkinAssetDecoder {
  const FlutterSkinAssetDecoder({
    this.codecFactory = _instantiate,
    this.lottieDecoder = KLottieThumb.decode,
    this.timeBox = skinInstallDecodeTimeBox,
  });

  final SkinInstallCodecFactory codecFactory;
  final SkinInstallLottieDecoder lottieDecoder;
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

  @override
  Future<SkinDecodeProblem?> checkPackage(SkinPackage package) async {
    final spec = package.manifest.seekbar;
    final checkedImages = <String>{};

    final track = spec.track;
    if (track is SceneTrack) {
      for (final path in [track.rest, track.played]) {
        if (!checkedImages.add(path)) continue;
        final problem = await _checkImage(path, package.assets);
        if (problem != null) return problem;
      }
    }

    final thumb = spec.thumb;
    if (thumb is SpriteThumb) {
      checkedImages.add(thumb.image);
      final problem = await _checkImage(
        thumb.image,
        package.assets,
        frames: thumb.frames,
      );
      if (problem != null) return problem;
    } else if (thumb is LottieThumb) {
      final problem = await _checkLottie(thumb, package.assets);
      if (problem != null) return problem;
    }

    final emitter = spec.emitter;
    if (emitter != null && checkedImages.add(emitter.image)) {
      final problem = await _checkImage(emitter.image, package.assets);
      if (problem != null) return problem;
    }
    return null;
  }

  Future<SkinDecodeProblem?> _checkImage(
    String path,
    Map<String, Uint8List> assets, {
    int frames = 1,
  }) async {
    final name = assetNameOf(path);
    final bytes = name == null ? null : assets[name];
    if (name == null || bytes == null) {
      return SkinDecodeProblem(asset: path, reason: 'missing');
    }
    final header = readImageHeader(name, bytes);
    if (header.problem != null) {
      return SkinDecodeProblem(asset: path, reason: header.problem!);
    }
    if (frames < 1 || header.width % frames != 0) {
      return SkinDecodeProblem(asset: path, reason: ImageProblem.size);
    }
    final work = _decodeImageOnce(path, bytes);
    try {
      return await work.timeout(timeBox);
    } on TimeoutException {
      unawaited(work.then((_) {}, onError: (Object _) {}));
      _log.warning('Skin install image decode timed out');
      return SkinDecodeProblem(asset: path, reason: 'timeout');
    }
  }

  Future<SkinDecodeProblem?> _decodeImageOnce(
    String path,
    Uint8List bytes,
  ) async {
    ui.Codec? codec;
    ui.Image? image;
    try {
      codec = await codecFactory(bytes);
      if (codec.frameCount != 1) {
        return SkinDecodeProblem(asset: path, reason: 'frames');
      }
      final frame = await codec.getNextFrame();
      image = frame.image;
      return null;
    } on Object catch (error) {
      _log.warning('Skin install image decode failed: ${error.runtimeType}');
      return SkinDecodeProblem(asset: path, reason: 'decode');
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  Future<SkinDecodeProblem?> _checkLottie(
    LottieThumb thumb,
    Map<String, Uint8List> assets,
  ) async {
    final path = thumb.lottie;
    final name = assetNameOf(path);
    final bytes = name == null ? null : assets[name];
    if (name == null || bytes == null) {
      return SkinDecodeProblem(asset: path, reason: 'missing');
    }
    final names = thumb.recolor.keys.toList();
    final paused = thumb.pausedFrame;
    final LottieChecked checked;
    try {
      checked = await Isolate.run(
        () => checkLottieFull(bytes, recolor: names, pausedFrame: paused),
      );
    } on Object catch (error) {
      _log.warning('Skin install Lottie check failed: ${error.runtimeType}');
      return SkinDecodeProblem(asset: path, reason: 'decode');
    }
    if (checked.problem != null) {
      return SkinDecodeProblem(asset: path, reason: checked.problem!);
    }
    try {
      final parsed = await lottieDecoder(checked.canonical!, timeout: timeBox);
      if (parsed == null) {
        return SkinDecodeProblem(asset: path, reason: 'decode');
      }
      return null;
    } on TimeoutException {
      _log.warning('Skin install Lottie decode timed out');
      return SkinDecodeProblem(asset: path, reason: 'timeout');
    } on Object catch (error) {
      _log.warning('Skin install Lottie decode failed: ${error.runtimeType}');
      return SkinDecodeProblem(asset: path, reason: 'decode');
    }
  }
}
