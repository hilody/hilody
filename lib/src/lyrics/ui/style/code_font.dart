import 'package:material_ui/material_ui.dart';

import '../../../plugins/domain/package/lyrics_spec.dart';

/// The code font the app ships (pubspec.yaml).
const String codeFontFamily = 'HilodyMono';

/// The family of a skin's font; null is the app's own.
String? lyricsSkinFamily(LyricsSkinFont font) => switch (font) {
  LyricsSkinFont.sans => null,
  LyricsSkinFont.serif => 'serif',
  LyricsSkinFont.mono || LyricsSkinFont.jetbrainsMono => codeFontFamily,
  LyricsSkinFont.vt323 => 'HilodyTerm',
  LyricsSkinFont.xanhMono => 'HilodyXanh',
  LyricsSkinFont.plexMono => 'HilodySlab',
  LyricsSkinFont.mplusCode => 'HilodyRound',
  LyricsSkinFont.alegreya => 'HilodyAlegreya',
  LyricsSkinFont.itim => 'HilodyItim',
};

/// The skin families the app ships in one weight only.
const Set<String> _oneWeight = {'HilodyTerm', 'HilodyXanh', 'HilodyItim'};

/// How large the faces the app ships look next to its own (Nunito): a size is
/// multiplied by this, so that each face looks as large as the others.
const Map<String, double> _looks = {
  'HilodyTerm': 1.28,
  'HilodyAlegreya': 1.1,
  'HilodyItim': 1.06,
  codeFontFamily: 0.88,
};

/// The factor on a size of [family] for [text]; 1 for a text with letters the
/// face does not hold, which the app font draws.
double lyricsFaceScale(String? family, String text) =>
    _foreignLetter.hasMatch(text) ? 1 : _looks[family] ?? 1;

/// [style], made for the app's font, as [text] is set in its own family: in a
/// weight that family has, as large as it should look, on rows of the same
/// height. Once on a style: a second call would grow it again.
TextStyle lyricsFace(TextStyle style, String text) {
  final face = lyricsFaceWeight(style);
  final scale = lyricsFaceScale(face.fontFamily, text);
  return scale == 1
      ? face
      : face.copyWith(
          fontSize: face.fontSize! * scale,
          height: face.height! / scale,
        );
}

/// [style] in a weight its family has: a heavier one would be faked.
TextStyle lyricsFaceWeight(TextStyle style) =>
    _oneWeight.contains(style.fontFamily)
    ? style.copyWith(fontWeight: FontWeight.w400)
    : style;

/// A letter the cuts of the shipped faces do not hold
/// (tool/subset_code_font.sh).
final _foreignLetter = RegExp(
  r'(?![\u0041-\u007A\u00AA-\u017F\u01A0-\u01B0\u1E00-\u1EFF])\p{L}',
  unicode: true,
);

/// [style], or with the [app] font for a text the code font cannot write: the
/// list draws those letters with it, and a monospace one asked for first would
/// have the system pick its own.
TextStyle codeWriting(TextStyle style, String text, String? app) =>
    app != null && _foreignLetter.hasMatch(text)
    ? style.copyWith(fontFamily: app, fontFamilyFallback: const [])
    : style;
