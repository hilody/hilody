import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/ui/style/code_colors.dart';
import 'package:hilody/src/lyrics/ui/style/code_skin.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

LyricsListColours _colours(
  int background, {
  int text = 0xF0F0F0,
  SkinColor? function,
  SkinColor? accent,
  int? pattern,
}) => (
  background: [background],
  text: text,
  artist: null,
  function: function,
  code: null,
  comment: null,
  primary: accent,
  line: null,
  pattern: pattern,
);

void main() {
  test('without colours of its own a skin paints none', () {
    expect(
      const CodeDrawing(list: LyricsList()).palette(const ColorScheme.dark()),
      isNull,
    );
  });

  test('a dark app takes the dark colours and the accent of the skin', () {
    final drawing = CodeDrawing(
      list: LyricsList(
        light: _colours(0xFFFFFF, text: 0x101010),
        dark: _colours(0x000000, accent: const SkinRgbColor(0x40C0A0)),
      ),
    );
    final dark = drawing.palette(const ColorScheme.dark())!;
    expect(dark.grounds, const [Color(0xFF000000)]);
    expect(dark.accent, const Color(0xFF40C0A0));
    expect(drawing.palette(const ColorScheme.light())!.grounds, const [
      Color(0xFFFFFFFF),
    ]);
  });

  test('a theme role that reads on the ground and not on the texture over it '
      'gives way to the words', () {
    final scheme = const ColorScheme.dark().copyWith(
      primary: const Color(0xFF6A6A6A),
    );
    Color call(CodeTexture? texture) => CodeDrawing(
      list: LyricsList(
        texture: texture,
        light: _colours(
          0x000000,
          function: const SkinRoleColor(SkinRole.primary),
          accent: const SkinRoleColor(SkinRole.primary),
          pattern: 0x303030,
        ),
      ),
    ).palette(scheme)!.call;

    expect(call(null), scheme.primary);
    // A rule beside the words is not behind them.
    expect(call(CodeTexture.guides), scheme.primary);
    expect(call(CodeTexture.scanlines), const Color(0xFFF0F0F0));
  });

  test('a sung line reads 3 to 1 at its faintest, on the texture too', () {
    CodePalette palette(CodeTexture? texture) => CodeDrawing(
      list: LyricsList(
        texture: texture,
        light: _colours(0x000000, text: 0x909090, pattern: 0x303030),
      ),
    ).palette(const ColorScheme.dark())!;
    final bare = palette(null), lined = palette(CodeTexture.scanlines);
    expect(bare.faintest, greaterThan(codeFaintest));
    expect(lined.faintest, greaterThan(bare.faintest));
    for (final ground in lined.measured) {
      expect(
        contrastRatio(
          Color.alphaBlend(
            lined.text.withValues(alpha: lined.faintest),
            ground,
          ),
          ground,
        ),
        greaterThanOrEqualTo(3),
      );
    }
  });
}
