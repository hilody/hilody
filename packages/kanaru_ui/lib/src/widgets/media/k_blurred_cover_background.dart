import 'package:material_ui/material_ui.dart';

import '../../tokens/k_motion.dart';
import '../k_cover.dart';
import '../k_icon_button_colors.dart';
import 'blurred_cover_scrim.dart';

/// The dark surface a [KBlurredCoverBackground] draws until its cover is
/// known, and under it: the Material 3 baseline dark `surfaceContainerHigh`,
/// the same in both themes so the white foreground never flips colour when
/// the picture arrives.
const blurredCoverNeutral = Color(0xFF2B2930);

/// Label colour on a white filled button of the card (the baseline dark
/// `surface`).
const _onWhite = Color(0xFF1C1B1F);

/// Key of the fading layer (picture and scrim), for tests.
const blurredCoverFadeKey = ValueKey<String>('blurredCoverFade');

/// How far the picture reaches past each edge, so the upscaling never shows
/// its own border.
const _bleed = 24.0;

/// A card background made of the blurred cover: the cover is decoded small
/// (the caller gives [image], e.g. a `ResizeImage` of 48 px) and scaled up to
/// fill the card, which blurs it with no `BackdropFilter`; a black scrim
/// ([blurredCoverScrimAlpha] from [palette]) keeps white text readable on its
/// brightest colour.
///
/// - [image] / [palette]: both null or empty = not known: the neutral dark
///   surface only. When both are there the picture and the scrim fade in over
///   [KMotion.coverFade] (at once with animations off).
/// - Covers ([KCover]) inside [child] get a 1 dp white 25 % outline.
/// - [child] gets a white foreground in either theme: `onSurface` white,
///   `onSurfaceVariant` white 85 %, `primary` white (focus ring, filled icon)
///   with a dark `onPrimary` (a filled button is white with a dark label),
///   white icon buttons and white hover / pressed layers (8 / 12 %).
class KBlurredCoverBackground extends StatelessWidget {
  const KBlurredCoverBackground({
    super.key,
    required this.image,
    required this.palette,
    required this.child,
  });

  final ImageProvider? image;
  final List<Color>? palette;
  final Widget child;

  /// White at the strength of the second / third line.
  static final _line = const Color(0xFFFFFFFF)
      .withValues(alpha: blurredCoverLineAlpha);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const white = Color(0xFFFFFFFF);
    final scheme = theme.colorScheme.copyWith(
      onSurface: white,
      onSurfaceVariant: _line,
      primary: white,
      onPrimary: _onWhite,
      surface: blurredCoverNeutral,
    );
    final inkTheme = theme.copyWith(
      colorScheme: scheme,
      textTheme: theme.textTheme.apply(bodyColor: white, displayColor: white),
      hoverColor: white.withValues(alpha: 0.08),
      highlightColor: white.withValues(alpha: 0.12),
      splashColor: white.withValues(alpha: 0.12),
      focusColor: white.withValues(alpha: 0.12),
    );
    final picture = image, colours = palette;
    final ready = picture != null && colours != null && colours.isNotEmpty;
    final fade = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : KMotion.coverFade;
    return Stack(
      children: [
        const Positioned.fill(child: ColoredBox(color: blurredCoverNeutral)),
        if (ready)
          Positioned.fill(
            child: _Picture(
              image: picture,
              scrim: blurredCoverScrimAlpha(
                colours,
                brightness: theme.brightness,
                inks: [scheme.primary],
              ),
              duration: fade,
            ),
          ),
        Theme(
          data: inkTheme,
          child: KIconButtonColors(
            rest: white,
            hover: white,
            // Covers on the card get a thin white outline (the picture
            // behind is the same image).
            child: KCoverOutlineScope(
              child: DefaultTextStyle.merge(
                style: const TextStyle(color: white),
                child: child,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The upscaled picture with its scrim. Both fade in from the first decoded
/// frame (a picture that fails to decode draws nothing, scrim included).
class _Picture extends StatelessWidget {
  const _Picture({
    required this.image,
    required this.scrim,
    required this.duration,
  });

  final ImageProvider image;
  final double scrim;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            left: -_bleed,
            top: -_bleed,
            right: -_bleed,
            bottom: -_bleed,
            child: Image(
              key: ValueKey(image),
              image: image,
              fit: BoxFit.cover,
              // Smooth interpolation of a small picture is the blur.
              filterQuality: FilterQuality.high,
              gaplessPlayback: true,
              excludeFromSemantics: true,
              frameBuilder: (context, picture, frame, sync) => frame == null
                  ? const SizedBox.shrink()
                  : TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: duration,
                      curve: Curves.easeInOut,
                      builder: (context, t, child) => Opacity(
                        key: blurredCoverFadeKey,
                        opacity: t,
                        child: child,
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          picture,
                          ColoredBox(color: Color.fromRGBO(0, 0, 0, scrim)),
                        ],
                      ),
                    ),
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
  }
}
