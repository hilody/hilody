import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../tokens/k_icon_size.dart';
import '../tokens/k_shape.dart';

/// A square tile that shows a picture, else a glyph on a `secondaryContainer`
/// square (also when the picture is damaged and cannot be decoded). Used for
/// plugin icons.
///
/// [bytes] must have passed the package icon check (`iconProblem`: PNG
/// signature, IHDR, at most 64 KB and 256 px); pass null otherwise. The tile
/// decodes the picture at no more than its own pixel size.
///
/// Radius and glyph size follow [size]: below [largeFrom] the tile has the
/// `xs` radius and a glyph of 70 % of the side; from [largeFrom] it has the
/// `sm` radius and the largest [KIconSize] that fits 60 % of the side.
/// Decorative: it adds no semantics, the owner names the thing in text.
class KImageTile extends StatelessWidget {
  const KImageTile({
    super.key,
    required this.bytes,
    required this.glyph,
    required this.size,
  });

  final Uint8List? bytes;
  final IconData glyph;
  final double size;

  /// First side that counts as a large tile.
  static const double largeFrom = 40;

  static const _glyphSteps = [
    KIconSize.hero,
    KIconSize.xl,
    KIconSize.lg,
    KIconSize.md,
    KIconSize.sm,
    KIconSize.xs,
  ];

  static bool _isLarge(double size) => size >= largeFrom;

  /// Corner radius of a tile of [size].
  static BorderRadius radiusOf(double size) =>
      _isLarge(size) ? KRadius.sm : KRadius.xs;

  /// Glyph size of a tile of [size].
  static double glyphSizeOf(double size) {
    if (!_isLarge(size)) return size * 0.7;
    final room = size * 0.6;
    return _glyphSteps.firstWhere((s) => s <= room, orElse: () => KIconSize.xs);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final glyphBox = ColoredBox(
      color: scheme.secondaryContainer,
      child: Icon(
        glyph,
        size: glyphSizeOf(size),
        color: scheme.onSecondaryContainer,
      ),
    );
    final picture = bytes;
    final Widget face;
    if (picture == null) {
      face = glyphBox;
    } else {
      final px = (size * MediaQuery.devicePixelRatioOf(context)).ceil();
      face = Image(
        image: ResizeImage.resizeIfNeeded(px, px, MemoryImage(picture)),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        // A damaged picture falls back to the glyph.
        errorBuilder: (_, _, _) => glyphBox,
      );
    }
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: ClipRRect(borderRadius: radiusOf(size), child: face),
      ),
    );
  }
}
