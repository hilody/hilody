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

/// [style] in a weight its family has: a heavier one would be faked.
TextStyle lyricsFaceWeight(TextStyle style) =>
    _oneWeight.contains(style.fontFamily)
    ? style.copyWith(fontWeight: FontWeight.w400)
    : style;

/// A letter the cut of the code font does not hold (tool/subset_code_font.sh).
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
