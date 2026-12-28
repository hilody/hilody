import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../../plugins/domain/package/seekbar_spec.dart';
import 'code_font.dart' show lyricsSkinFamily;

/// A skin's colour in [scheme]; null leaves the app's own.
Color? lyricsSkinColour(SkinColor? colour, ColorScheme scheme) =>
    switch (colour) {
      null => null,
      SkinRgbColor(:final rgb) => Color(0xFF000000 | rgb),
      SkinRoleColor(:final role) => switch (role) {
        SkinRole.primary => scheme.primary,
        SkinRole.secondary => scheme.secondary,
        SkinRole.tertiary => scheme.tertiary,
        SkinRole.onSurface => scheme.onSurface,
        SkinRole.onSurfaceVariant => scheme.onSurfaceVariant,
      },
    };

/// Black or white, whichever reads better on [fill]: a skin never sets the
/// colour of the text.
Color lyricsSkinInk(Color fill) =>
    contrastRatio(Colors.white, fill) >= contrastRatio(Colors.black, fill)
    ? Colors.white
    : Colors.black;

/// [scheme] with the skin's two colours as the grounds of the sung bubbles.
ColorScheme lyricsSkinBubbles(ColorScheme scheme, LyricsSpec? skin) {
  final first = lyricsSkinColour(skin?.primary, scheme);
  final second = lyricsSkinColour(skin?.secondary, scheme);
  return scheme.copyWith(
    primary: first,
    onPrimary: first == null ? null : lyricsSkinInk(first),
    tertiary: second,
    onTertiary: second == null ? null : lyricsSkinInk(second),
  );
}

/// The accent of [skin] in [scheme]; null leaves the app's own.
Color? lyricsSkinPrimary(LyricsSpec? skin, ColorScheme scheme) =>
    lyricsSkinColour(
      scheme.brightness == Brightness.dark
          ? skin?.darkPrimary ?? skin?.primary
          : skin?.primary,
      scheme,
    );

/// [builder] with `primary` as the skin colours the track: moved towards
/// `onSurface` just far enough to read at 3 : 1 on the ground of the page.
Widget lyricsSkinTrack(
  LyricsSpec? skin,
  Widget Function(BuildContext context, ColorScheme scheme) builder,
) => Builder(
  builder: (context) {
    final scheme = Theme.of(context).colorScheme;
    final seed = lyricsSkinPrimary(skin, scheme);
    if (seed == null) return builder(context, scheme);
    return KGroundAccent(
      seed: seed,
      builder: (context, track) => builder(
        context,
        scheme.copyWith(primary: track, onPrimary: lyricsSkinInk(track)),
      ),
    );
  },
);

/// [child] with the lines set in the skin's font; a character it lacks falls
/// back to the app's.
Widget lyricsSkinFace(LyricsSpec? skin, Widget child) {
  // Typed rows set their own face; the app's font stays behind them.
  final family = skin == null || skin.list?.reveal == LyricsReveal.type
      ? null
      : lyricsSkinFamily(skin.font);
  if (family == null) return child;
  return Builder(
    builder: (context) {
      final theme = Theme.of(context);
      TextStyle faced(TextStyle style) => style.copyWith(
        fontFamily: family,
        fontFamilyFallback: [?style.fontFamily],
      );
      final text = theme.textTheme;
      return Theme(
        data: theme.copyWith(
          textTheme: text.copyWith(
            bodyLarge: faced(text.bodyLarge!),
            bodyMedium: faced(text.bodyMedium!),
          ),
        ),
        child: child,
      );
    },
  );
}
