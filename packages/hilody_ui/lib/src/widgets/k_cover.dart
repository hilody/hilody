import 'package:material_ui/material_ui.dart';

import '../icons/k_icons.dart';
import '../tokens/k_motion.dart';
import '../tokens/k_shape.dart';

/// Deterministic 32-bit FNV-1a hash over the UTF-16 code units of [seed].
/// Unlike `String.hashCode` it is the same on every run and platform, so a
/// placeholder keeps its colour. It is a local copy because hilody_ui cannot
/// import the app's stable hash (the app depends on this package, not the
/// other way round). Not part of the package API.
@visibleForTesting
int coverSeedHash(String seed) {
  var h = 0x811c9dc5;
  for (final unit in seed.codeUnits) {
    h = ((h ^ unit) * 0x01000193) & 0xffffffff;
  }
  return h;
}

/// Colours of the cover placeholder for a seed, so other surfaces (a colour
/// tile, a genre chip) can match the placeholder a [KCover] would draw.
class KCoverPlaceholderColors {
  const KCoverPlaceholderColors._(this.fill, this.ink);

  /// Colours for [seed] in [brightness]: the hue comes from the seed's stable
  /// hash, so the same seed always gets the same colour.
  factory KCoverPlaceholderColors.of(String seed, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final hue = (coverSeedHash(seed) % 360).toDouble();
    return KCoverPlaceholderColors._(
      HSLColor.fromAHSL(1, hue, 0.35, dark ? 0.28 : 0.82).toColor(),
      HSLColor.fromAHSL(1, hue, 0.35, dark ? 0.75 : 0.35).toColor(),
    );
  }

  /// Background of the placeholder.
  final Color fill;

  /// Icon colour on [fill].
  final Color ink;
}

/// Key of the outline a [KCover] draws inside a [KCoverOutlineScope], for
/// tests.
const kCoverOutlineKey = ValueKey<String>('kCoverOutline');

/// Covers below this widget get a 1 dp white 25 % outline on their own shape,
/// so a small cover does not melt into a backdrop made from the same picture
/// ([KBlurredCoverBackground] provides it). Covers elsewhere have none.
class KCoverOutlineScope extends InheritedWidget {
  const KCoverOutlineScope({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KCoverOutlineScope>() != null;

  @override
  bool updateShouldNotify(KCoverOutlineScope oldWidget) => false;
}

/// Square (or round) cover art. Decodes at `size x devicePixelRatio`, shows
/// the loading box while decoding, fades the image in and falls back to a
/// placeholder (colour picked from [placeholderSeed]) when [image] is null or
/// fails to load. [errorFallback], when given, replaces the
/// placeholder only for a load failure (for example a custom cover that no
/// longer decodes falls back to the automatic cover).
class KCover extends StatelessWidget {
  const KCover({
    super.key,
    required this.image,
    required this.size,
    required this.placeholderSeed,
    this.radius,
    this.circle = false,
    this.placeholderIcon,
    this.errorFallback,
    this.blankUntilImage = false,
    this.decodeSize,
    this.decodePixels,
    this.filterQuality = FilterQuality.medium,
    this.preview,
    this.previewSize,
  }) : loading = false;

  /// Skeleton for "not yet known which image this is": a plain
  /// `surfaceContainerHigh` box of the same size and shape as the cover, no
  /// icon, no shimmer. The seed placeholder (colour and icon) stays for "no
  /// cover" or a failed image.
  const KCover.loading({
    super.key,
    required this.size,
    this.radius,
    this.circle = false,
  }) : image = null,
       placeholderSeed = '',
       placeholderIcon = null,
       errorFallback = null,
       blankUntilImage = false,
       decodeSize = null,
       decodePixels = null,
       filterQuality = FilterQuality.medium,
       preview = null,
       previewSize = null,
       loading = true;

  final ImageProvider? image;
  final double size;
  final String placeholderSeed;
  final BorderRadius? radius;
  final bool circle;
  final IconData? placeholderIcon;

  /// Shown instead of the placeholder when [image] fails to load.
  final Widget? errorFallback;

  /// When true, paints nothing while [image] is null, still decoding, or
  /// failed to decode (no loading box, no placeholder, no fade-in). Used when
  /// a sharp cover sits above an already-painted thumbnail during a flight.
  final bool blankUntilImage;

  /// Logical size used for image decoding instead of [size], so an animated
  /// cover can keep one constant cache key while its box resizes.
  final double? decodeSize;

  /// Cells of the decoded picture along each side, in real pixels whatever the
  /// screen: with [FilterQuality.none] that many blocks are seen. Wins over
  /// [decodeSize].
  final int? decodePixels;

  /// How the decoded picture is stretched to [size].
  final FilterQuality filterQuality;

  /// A smaller copy of the picture, drawn until [image] is there, so a cover
  /// already seen small does not start from an empty box. With [previewSize]
  /// as the other cover's [decodeSize] it is read from the image cache. Not
  /// drawn with [blankUntilImage].
  final ImageProvider? preview;
  final double? previewSize;

  /// Drawing the skeleton of [KCover.loading].
  final bool loading;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      final box = _LoadingBox(size: size);
      return _outlined(
        context,
        circle
            ? ClipOval(child: box)
            : ClipRRect(borderRadius: radius ?? KRadius.sm, child: box),
      );
    }
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final px = decodePixels ?? ((decodeSize ?? size) * dpr).ceil();
    final provider = image;
    if (blankUntilImage) {
      if (provider == null) return SizedBox.square(dimension: size);
      final img = Image(
        image: ResizeImage(
          provider,
          width: px,
          height: px,
          policy: ResizeImagePolicy.fit,
        ),
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: filterQuality,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => SizedBox.square(dimension: size),
        frameBuilder: (context, child, frame, sync) {
          if (sync || frame != null) return child;
          return SizedBox.square(dimension: size);
        },
      );
      return circle
          ? ClipOval(child: img)
          : ClipRRect(borderRadius: radius ?? KRadius.sm, child: img);
    }
    final placeholder = _Placeholder(
      seed: placeholderSeed,
      size: size,
      icon: placeholderIcon ?? KIcons.songs,
    );
    final small = preview;
    // What is drawn while [image] is not there; [waiting] until the preview is.
    Widget under(Widget waiting) => small == null
        ? waiting
        : Image(
            image: ResizeImage(
              small,
              width: ((previewSize ?? size) * dpr).ceil(),
              height: ((previewSize ?? size) * dpr).ceil(),
              policy: ResizeImagePolicy.fit,
            ),
            width: size,
            height: size,
            fit: BoxFit.cover,
            filterQuality: filterQuality,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => waiting,
            frameBuilder: (context, child, frame, sync) =>
                sync || frame != null ? child : waiting,
          );
    final Widget content = provider == null
        ? under(placeholder)
        : Image(
            image: ResizeImage(
              provider,
              width: px,
              height: px,
              policy: ResizeImagePolicy.fit,
            ),
            width: size,
            height: size,
            fit: BoxFit.cover,
            filterQuality: filterQuality,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => errorFallback ?? placeholder,
            frameBuilder: (context, child, frame, sync) {
              if (sync) return child;
              return Stack(
                fit: StackFit.passthrough,
                children: [
                  // While the image decodes: the preview or the loading box,
                  // not the seed placeholder (that one means "no cover" /
                  // "failed").
                  under(_LoadingBox(size: size)),
                  AnimatedOpacity(
                    opacity: frame == null ? 0 : 1,
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : KMotion.normal,
                    child: child,
                  ),
                ],
              );
            },
          );
    return _outlined(
      context,
      circle
          ? ClipOval(child: content)
          : ClipRRect(borderRadius: radius ?? KRadius.sm, child: content),
    );
  }

  /// Inside a [KCoverOutlineScope]: the clipped cover with a 1 dp white 25 %
  /// border on top, following its shape.
  Widget _outlined(BuildContext context, Widget clipped) {
    if (!KCoverOutlineScope.of(context)) return clipped;
    const side = BorderSide(color: Color(0x40FFFFFF));
    return DecoratedBox(
      key: kCoverOutlineKey,
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : radius ?? KRadius.sm,
        border: Border.fromBorderSide(side),
      ),
      child: clipped,
    );
  }
}

/// Plain `surfaceContainerHigh` box: "not yet known / still decoding".
class _LoadingBox extends StatelessWidget {
  const _LoadingBox({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
    ),
    child: SizedBox.square(dimension: size),
  );
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({
    required this.seed,
    required this.size,
    required this.icon,
  });

  final String seed;
  final double size;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = KCoverPlaceholderColors.of(
      seed,
      Theme.of(context).brightness,
    );
    final fill = colors.fill;
    final ink = colors.ink;
    return DecoratedBox(
      decoration: BoxDecoration(color: fill),
      child: SizedBox.square(
        dimension: size,
        child: Center(
          child: Icon(icon, size: size * 0.45, color: ink),
        ),
      ),
    );
  }
}
