import 'dart:math' as math;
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

  /// Decode cap that keeps the aspect ratio: only the shorter side is set to
  /// [px], so `BoxFit.cover` crops the centre as it would a full-size decode.
  /// Never upscales. When the PNG header cannot be read, falls back to
  /// capping the width alone (the engine keeps the ratio).
  static (int?, int?) _decodeCap(Uint8List png, int px) {
    if (png.length < 24) return (px, null);
    final header = ByteData.sublistView(png);
    final width = header.getUint32(16);
    final height = header.getUint32(20);
    if (width == 0 || height == 0) return (px, null);
    if ((width < height ? width : height) <= px) return (null, null);
    return width <= height ? (px, null) : (null, px);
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
      final (cacheWidth, cacheHeight) = _decodeCap(picture, px);
      face = Image(
        image: ResizeImage.resizeIfNeeded(
          cacheWidth,
          cacheHeight,
          MemoryImage(picture),
        ),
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

/// A rectangular memory-backed preview picture sized for `BoxFit.cover` so
/// large previews decode at cover resolution without upscaling blur.
///
/// When [intrinsicSize] is provided, the decode width is
/// `ceil(intrinsicWidth * max(boxWidth * dpr / intrinsicWidth,
/// boxHeight * dpr / intrinsicHeight))` (the engine keeps the aspect ratio),
/// so the decoded picture covers the box on both axes. When `scale >= 1` or
/// [intrinsicSize] is null, the picture is decoded without resizing.
class KPreviewImage extends StatelessWidget {
  const KPreviewImage({
    super.key,
    required this.bytes,
    this.height,
    required this.borderRadius,
    required this.errorBuilder,
    this.intrinsicSize,
    this.fit = BoxFit.cover,
    this.filterQuality = FilterQuality.medium,
  });

  final Uint8List bytes;
  final double? height;
  final BorderRadius borderRadius;
  final ImageErrorWidgetBuilder errorBuilder;
  final Size? intrinsicSize;
  final BoxFit fit;
  final FilterQuality filterQuality;

  static int? _decodeWidth({
    required Size? intrinsicSize,
    required double boxWidth,
    required double boxHeight,
    required double dpr,
  }) {
    if (intrinsicSize == null) return null;
    final iw = intrinsicSize.width;
    final ih = intrinsicSize.height;
    if (!iw.isFinite || !ih.isFinite || iw <= 0 || ih <= 0) return null;
    if (!boxWidth.isFinite ||
        !boxHeight.isFinite ||
        !dpr.isFinite ||
        boxWidth <= 0 ||
        boxHeight <= 0 ||
        dpr <= 0) {
      return null;
    }
    final scale = math.max((boxWidth * dpr) / iw, (boxHeight * dpr) / ih);
    if (scale >= 1) return null;
    final width = (iw * scale).ceil();
    if (width >= iw) return null;
    return math.max(1, width);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final effectiveHeight =
            height ?? (box.hasBoundedHeight ? box.maxHeight : null);
        final cacheWidth = box.hasBoundedWidth && effectiveHeight != null
            ? _decodeWidth(
                intrinsicSize: intrinsicSize,
                boxWidth: box.maxWidth,
                boxHeight: effectiveHeight,
                dpr: dpr,
              )
            : null;
        return ClipRRect(
          borderRadius: borderRadius,
          child: Image(
            image: ResizeImage.resizeIfNeeded(
              cacheWidth,
              null,
              MemoryImage(bytes),
            ),
            width: double.infinity,
            height: effectiveHeight,
            fit: fit,
            gaplessPlayback: true,
            filterQuality: filterQuality,
            errorBuilder: errorBuilder,
          ),
        );
      },
    );
  }
}
