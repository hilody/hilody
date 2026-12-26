import 'lyrics_dialog_spec.dart';
import 'seekbar_spec.dart';

export 'lyrics_dialog_spec.dart';

/// How a lyrics skin draws the lines (`lyrics.kind`).
enum LyricsSkinKind { chat, route, scene, code, dialog }

/// `lyrics.font`; a character the face lacks falls back to the app's font.
/// The names after `mono` are the faces the app ships.
enum LyricsSkinFont {
  sans,
  serif,
  mono,
  jetbrainsMono,
  vt323,
  xanhMono,
  plexMono,
  mplusCode,
  alegreya,
  itim,
}

/// Height of one tile of a lyrics scene, in dp.
const lyricsTileHeightRange = (min: 240.0, max: 480.0);

/// The two pictures of a `scene`, tiled down the side of the lyrics.
typedef LyricsScene = ({
  String rest,
  String played,
  double tileHeight,
  SkinColor? restTint,
});

/// How a `code` skin marks the line being sung.
enum CodeActiveLine { band, marker, pill, none }

/// The caret of a `code` skin that brings no picture of one.
enum CodeCaretShape { bar, block, underline }

/// What a `code` skin draws over its ground.
enum CodeTexture { halo, scanlines, ruled, guides, dots }

/// How dense each texture paints `colors.pattern` where it paints it.
double codeTextureDensity(CodeTexture texture) =>
    texture == CodeTexture.halo ? 0.34 : 1;

/// The longest side of a picture of a `code` skin, in pixels, and how many it
/// may bring besides its caret.
const int codeImageSide = 96;
const int codePictureCap = 6;

/// The widest glow a `code` skin may ask for.
const double codeGlowCap = 8;

/// The colours of a `code` skin for one brightness, held to what reads on its
/// ground. A null one is the colour of the words; [line] and [pattern] null
/// draw no fill and no texture.
typedef LyricsCodeColours = ({
  List<int> background,
  int text,
  SkinColor? primary,
  SkinColor? secondary,
  SkinColor? function,
  SkinColor? code,
  SkinColor? comment,
  SkinColor? accent,
  int? line,
  int? pattern,
});

/// A statement template around `{text}`: [head] and [tail] may name
/// `{artist}` and `{fn}`; [open] and [close] are the quote marks against the
/// words, both empty without any.
typedef CodeStatement = ({String head, String open, String close, String tail});

/// A comment template around `{text}`.
typedef CodeComment = ({String before, String after});

/// The statement and comment of the built-in style.
const CodeStatement codeDefaultStatement = (
  head: '{artist}.{fn}(',
  open: '"',
  close: '"',
  tail: ');',
);
const CodeComment codeDefaultComment = (before: '// ', after: '');

/// What only a `code` skin says. [light] null: the app's colours; [dark] null:
/// [light] in both themes. Empty [functions] are the app's.
class LyricsCode {
  const LyricsCode({
    this.light,
    this.dark,
    this.statement = codeDefaultStatement,
    this.comment = codeDefaultComment,
    this.functions = const [],
    this.numbers = true,
    this.activeLine = CodeActiveLine.band,
    this.caret = CodeCaretShape.bar,
    this.caretImage,
    this.texture,
    this.pictures = const [],
    this.glow = 0,
  });

  final LyricsCodeColours? light;
  final LyricsCodeColours? dark;
  final CodeStatement statement;
  final CodeComment comment;
  final List<String> functions;
  final bool numbers;
  final CodeActiveLine activeLine;
  final CodeCaretShape caret;
  final String? caretImage;
  final CodeTexture? texture;
  final List<String> pictures;

  /// How far the words of a line typed to its end glow; 0 is not at all.
  final double glow;
}

/// The `lyrics` block of `skin.json`. A null colour is the app's own; only a
/// `code` skin sets the colour of the text.
class LyricsSpec {
  const LyricsSpec({
    required this.kind,
    this.font = LyricsSkinFont.sans,
    this.primary,
    this.secondary,
    this.scene,
    this.code,
    this.dialog,
  });

  final LyricsSkinKind kind;
  final LyricsSkinFont font;
  final SkinColor? primary;
  final SkinColor? secondary;

  /// Set exactly when [kind] is [LyricsSkinKind.scene].
  final LyricsScene? scene;

  /// Set exactly when [kind] is [LyricsSkinKind.code].
  final LyricsCode? code;

  /// Set exactly when [kind] is [LyricsSkinKind.dialog].
  final LyricsDialog? dialog;
}
