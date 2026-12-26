import 'dart:typed_data';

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
    ?spec.code?.caretImage,
    ...?spec.code?.pictures,
  };

  @override
  void checkAssets(LyricsSpec spec, Map<String, Uint8List> assets) {
    final scene = spec.scene;
    if (scene != null) checkImagePair(scene.rest, scene.played, assets);
    if (spec.code == null) return;
    for (final path in assetsOf(spec)) {
      final header = checkSkinImage(path, assets);
      if (header.width > codeImageSide || header.height > codeImageSide) {
        throw PackageProblemError(
          InvalidAsset(
            path,
            'side',
            width: header.width,
            height: header.height,
          ),
        );
      }
    }
  }

  @override
  Iterable<SkinDecodeItem> decodeItems(LyricsSpec spec) => [
    for (final path in assetsOf(spec)) (path: path, frames: 1, lottie: null),
  ];
}
