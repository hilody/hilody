import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../../plugins/domain/package/seekbar_spec.dart';
import '../../../plugins/domain/package/skin_contrast.dart';
import '../../domain/code_name.dart' show codeFunctions;
import 'code_colors.dart' show codeFaintest;
import 'code_font.dart';
import 'lyrics_skin_paint.dart' show lyricsSkinColour;

/// How a face sets code: the size of the words against the line size, their
/// weight, and the height of their rows against their own size.
typedef CodeFace = ({
  String family,
  double scale,
  FontWeight weight,
  double rowHeight,
});

const CodeFace _jetBrains = (
  family: codeFontFamily,
  scale: 0.8,
  weight: FontWeight.w700,
  rowHeight: 1.45,
);

/// The face of a skin's font; the code font without one. Faces with one weight
/// are not emboldened.
CodeFace codeFace(LyricsSkinFont font) => switch (font) {
  LyricsSkinFont.sans ||
  LyricsSkinFont.mono ||
  LyricsSkinFont.jetbrainsMono => _jetBrains,
  LyricsSkinFont.serif => (
    family: 'serif',
    scale: 0.8,
    weight: FontWeight.w700,
    rowHeight: 1.45,
  ),
  LyricsSkinFont.vt323 => (
    family: lyricsSkinFamily(font)!,
    scale: 1.08,
    weight: FontWeight.w400,
    rowHeight: 1.1,
  ),
  LyricsSkinFont.xanhMono => (
    family: lyricsSkinFamily(font)!,
    scale: 0.92,
    weight: FontWeight.w400,
    rowHeight: 1.26,
  ),
  LyricsSkinFont.plexMono => (
    family: lyricsSkinFamily(font)!,
    scale: 0.78,
    weight: FontWeight.w700,
    rowHeight: 1.49,
  ),
  LyricsSkinFont.mplusCode => (
    family: lyricsSkinFamily(font)!,
    scale: 0.84,
    weight: FontWeight.w700,
    rowHeight: 1.38,
  ),
  // Faces of the dialog style: a code skin may still ask for them.
  LyricsSkinFont.alegreya || LyricsSkinFont.itim => (
    family: lyricsSkinFamily(font)!,
    scale: 0.84,
    weight: FontWeight.w400,
    rowHeight: 1.38,
  ),
};

/// The colours of a skin in one theme. [faintest]: how far a sung line may
/// fade and still read.
typedef CodePalette = ({
  List<Color> grounds,
  List<Color> measured,
  Color text,
  Color name,
  Color call,
  Color code,
  Color comment,
  Color accent,
  Color? line,
  Color? pattern,
  double faintest,
});

/// Everything a `code` skin changes in how the lines are drawn. The built-in
/// style is the one that changes nothing.
class CodeDrawing {
  const CodeDrawing({
    this.skin,
    this.code = const LyricsCode(),
    this.face = _jetBrains,
  });

  factory CodeDrawing.of(LyricsSpec? skin) => CodeDrawing(
    skin: skin,
    code: skin?.code ?? const LyricsCode(),
    face: codeFace(skin?.font ?? LyricsSkinFont.sans),
  );

  /// The installed spec, by which its files are found.
  final LyricsSpec? skin;
  final LyricsCode code;
  final CodeFace face;

  /// The paths of the pictures it brings.
  List<String> get art => [?code.caretImage, ...code.pictures];

  List<String> get functions =>
      code.functions.isEmpty ? codeFunctions : code.functions;

  /// Null: the colours are the theme's.
  CodePalette? palette(ColorScheme scheme) {
    final colours = scheme.brightness == Brightness.dark
        ? code.dark ?? code.light
        : code.light;
    if (colours == null) return null;
    Color rgb(int value) => Color(0xFF000000 | value);
    final grounds = [for (final g in colours.background) rgb(g)];
    final text = rgb(colours.text);
    final line = colours.line == null ? null : rgb(colours.line!);
    final bare = codeGroundSteps(colours.background);
    final measured = [
      for (final g in [
        ...bare,
        ...codeTexturedGrounds(bare, code.texture, colours.pattern),
      ])
        rgb(g),
    ];
    final beside = [
      ...measured,
      if (code.activeLine != CodeActiveLine.marker) ?line,
    ];
    // The readers cannot know what a theme role is.
    Color side(SkinColor? colour, double least, [List<Color>? on]) {
      final found = lyricsSkinColour(colour, scheme);
      return found != null &&
              (colour is! SkinRoleColor ||
                  (on ?? beside).every((g) => contrastRatio(found, g) >= least))
          ? found
          : text;
    }

    var faintest = codeFaintest;
    while (faintest < 1 &&
        !measured.every(
          (g) =>
              contrastRatio(
                Color.alphaBlend(text.withValues(alpha: faintest), g),
                g,
              ) >=
              3,
        )) {
      faintest += 0.02;
    }
    return (
      grounds: grounds,
      measured: measured,
      text: text,
      name: side(colours.primary, 3),
      call: side(colours.function, 3),
      code: side(colours.code, 3),
      comment: side(colours.comment, 4.5),
      accent: side(colours.accent, 3, [for (final g in bare) rgb(g)]),
      line: line,
      pattern: colours.pattern == null ? null : rgb(colours.pattern!),
      faintest: faintest > 1 ? 1 : faintest,
    );
  }
}
