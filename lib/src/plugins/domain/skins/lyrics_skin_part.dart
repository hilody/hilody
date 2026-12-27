import 'dart:math' as math;
import 'dart:typed_data';

import '../package/image_header.dart';
import '../package/lyrics_spec.dart';
import '../package/lyrics_spec_read.dart';
import '../package/package_problem.dart';
import '../package/seekbar_assets.dart';
import '../package/skin_warning.dart';
import 'skin_part.dart';

/// The lyrics (`lyrics`): the block is a [LyricsSpec].
class LyricsSkinPart extends SkinPart {
  const LyricsSkinPart({this.kinds = const {}});

  /// The kinds this build draws. While empty the part is hidden: a package
  /// installs its other parts, and one with only lyrics needs a newer app.
  final Set<LyricsSkinKind> kinds;

  @override
  String get name => 'lyrics';

  @override
  bool get isDrawable => kinds.isNotEmpty;

  @override
  bool get dropsWhenBroken => true;

  @override
  LyricsSpec? read(Object? raw, void Function(SkinWarning) onWarning) =>
      readLyricsSpec(raw, kinds: kinds, onWarning: onWarning);

  @override
  Set<String> assetsOf(LyricsSpec spec) => {
    if (spec.scene case final scene?) ...[scene.rest, scene.played],
    ?spec.list?.caretImage,
    ...?spec.list?.pictures,
    ?spec.list?.ballImage,
    ...?spec.dialog?.images,
  };

  @override
  void checkAssets(LyricsSpec spec, Map<String, Uint8List> assets) {
    final scene = spec.scene;
    if (scene != null) checkImagePair(scene.rest, scene.played, assets);
    if (spec.list != null) {
      for (final path in assetsOf(spec)) {
        _checkSides(path, assets, codeImageSide, codeImageSide);
      }
    }
    final dialog = spec.dialog;
    if (dialog == null) return;
    if (dialog.frame case final frame?) {
      for (final path in [frame.image, ?frame.darkImage]) {
        final header = _checkSides(
          path,
          assets,
          dialogFrameSide,
          dialogFrameSide,
        );
        // Two pixels to the dp: both corners of a side have to fit in it.
        if (frame.slice * 4 >= math.min(header.width, header.height)) {
          throw PackageProblemError(
            InvalidAsset(
              path,
              'slice',
              width: header.width,
              height: header.height,
            ),
          );
        }
      }
    }
    if (dialog.mark case final mark?) {
      _checkSides(mark.image, assets, dialogMarkSide, dialogMarkSide);
    }
    for (final layer in dialog.scene) {
      for (final path in [layer.image, ?layer.darkImage]) {
        _checkSides(path, assets, dialogSceneWidth, dialogSceneHeight);
      }
    }
  }

  ImageHeader _checkSides(
    String path,
    Map<String, Uint8List> assets,
    int width,
    int height,
  ) {
    final header = checkSkinImage(path, assets);
    if (header.width > width || header.height > height) {
      throw PackageProblemError(
        InvalidAsset(path, 'side', width: header.width, height: header.height),
      );
    }
    return header;
  }

  @override
  Iterable<SkinDecodeItem> decodeItems(LyricsSpec spec) => [
    for (final path in assetsOf(spec)) (path: path, frames: 1, lottie: null),
  ];
}
