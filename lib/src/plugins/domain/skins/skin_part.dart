import 'dart:typed_data';

import '../package/seekbar_spec.dart';
import '../package/skin_warning.dart';

/// One file of a part that has to decode once before install: an image (a
/// sprite when [frames] is over 1), or a Lottie thumb when [lottie] is set.
typedef SkinDecodeItem = ({String path, int frames, LottieThumb? lottie});

/// One part a skin package can carry: its block in `skin.json`, the files that
/// block names, and how to check them. `preview.<name>` holds its pictures.
abstract class SkinPart {
  const SkinPart();

  /// Key of the block in `skin.json`, the name in the stored `parts` column
  /// and in a catalog entry.
  String get name;

  /// Whether this build can draw anything of this part.
  bool get isDrawable;

  /// Whether a broken block of this part is left out, with a warning, when the
  /// package has another part to install.
  bool get dropsWhenBroken;

  /// Reads the block leniently. Null when this build cannot draw it; throws
  /// `PackageProblemError` when it is broken.
  Object? read(Object? raw, void Function(SkinWarning) onWarning);

  /// Every `assets/` path [spec] names, each once.
  Set<String> assetsOf(covariant Object spec);

  /// Header-only checks of the files [spec] names; throws
  /// `PackageProblemError` naming the asset.
  void checkAssets(covariant Object spec, Map<String, Uint8List> assets);

  /// The files of [spec] to decode once before install, in order.
  Iterable<SkinDecodeItem> decodeItems(covariant Object spec);
}
