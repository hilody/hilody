import 'lyrics_dialog_spec.dart';
import 'seekbar_spec.dart';

export 'lyrics_dialog_spec.dart';

/// How a lyrics skin draws the lines (`lyrics.kind`).
enum LyricsSkinKind { chat, route, list, dialog }

/// `lyrics.align` of a `list` or `route` skin.
enum LyricsSkinAlign { start, center }

/// How a `list` skin brings the words of a line: filled as they are sung, lit
/// whole as a ball touches them, or typed, which draws them as code.
enum LyricsReveal { sweep, bounce, type }

/// How a `list` skin shows the lines that are not the sung one.
enum LyricsOtherLines { dim, hide }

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

/// The two pictures of the `scene` of a `list` skin, tiled down the side of the lyrics.
typedef LyricsScene = ({
  String rest,
  String played,
  double tileHeight,
  SkinColor? restTint,
});

/// What a `list` skin draws over a stretch without words: the notes of the
/// list, or three dots filling with the seconds left.
enum LyricsGap { notes, dots }

/// How a `list` skin marks the line being sung.
enum CodeActiveLine { fill, band, marker, fade, none }

/// The caret of a typed skin that brings no picture of one.
enum CodeCaretShape { bar, block, underline }

/// What a `list` skin draws over its ground.
enum CodeTexture { halo, scanlines, ruled, guides, dots }

/// How dense each texture paints `colors.pattern` where it paints it.
double codeTextureDensity(CodeTexture texture) =>
    texture == CodeTexture.halo ? 0.34 : 1;

/// The longest side of a picture of a `list` skin, in pixels, and how many it
/// may bring besides its caret.
const int codeImageSide = 96;
const int codePictureCap = 6;

/// The widest glow a `list` skin may ask for.
const double codeGlowCap = 8;

/// The colours of a `list` skin for one brightness, held to what reads on its
/// ground. A null one is the colour of the words; [line] and [pattern] null
/// draw no fill and no texture.
typedef LyricsListColours = ({
  List<int> background,
  int text,
  SkinColor? artist,
  SkinColor? function,
  SkinColor? code,
  SkinColor? comment,
  SkinColor? primary,
  int? line,
  int? pattern,
});

/// A statement template around `{text}`: [head] and [tail] may name
/// `{artist}` and `{fn}`; [open] and [close] are the quote marks against the
/// words, both empty without any.
typedef CodeStatement = ({String head, String open, String close, String tail});

/// A comment template around `{text}`.
typedef CodeComment = ({String before, String after});

/// Nothing around the words: what a typed skin says nothing about.
const CodeStatement codeNoStatement = (head: '', open: '', close: '', tail: '');
const CodeComment codeNoComment = (before: '', after: '');

/// How the word being sung is told apart besides its colour.
enum LyricsWordMark { none, pill, underline }

/// The `activeWord` of a list skin. A null [color] leaves the letters as they
/// are, or on a pill as what reads on it; a null [markColor] is the accent.
typedef LyricsActiveWord = ({
  SkinColor? color,
  LyricsWordMark mark,
  SkinColor? markColor,
});

/// What a `list` skin without a scene says. [light] null: the app's colours;
/// [dark] null: [light] in both themes. Empty [functions] are the app's.
class LyricsList {
  const LyricsList({
    this.reveal = LyricsReveal.sweep,
    this.past = LyricsOtherLines.dim,
    LyricsOtherLines? upcoming,
    this.light,
    this.dark,
    this.statement = codeNoStatement,
    this.comment = codeNoComment,
    this.functions = const [],
    this.numbers = false,
    this.activeLine = CodeActiveLine.fill,
    this.caret = CodeCaretShape.bar,
    this.caretImage,
    this.texture,
    this.pictures = const [],
    this.glow = 0,
    this.gap = LyricsGap.notes,
    this.activeWord,
    this.ballImage,
  }) : upcoming =
           upcoming ??
           (identical(reveal, LyricsReveal.type)
               ? LyricsOtherLines.hide
               : LyricsOtherLines.dim);

  final LyricsReveal reveal;
  final LyricsOtherLines past;

  /// Hidden when nothing says so and the words are typed.
  final LyricsOtherLines upcoming;
  final LyricsListColours? light;
  final LyricsListColours? dark;
  final CodeStatement statement;
  final CodeComment comment;
  final List<String> functions;
  final bool numbers;
  final CodeActiveLine activeLine;
  final CodeCaretShape caret;
  final String? caretImage;
  final CodeTexture? texture;
  final List<String> pictures;

  /// How far the words of a line sung to its end glow; 0 is not at all.
  final double glow;

  /// Typed words keep the eight cells of their own.
  final LyricsGap gap;

  /// Null: the word being sung looks as the sung ones.
  final LyricsActiveWord? activeWord;

  /// The picture of the ball of a bouncing skin; null draws a dot.
  final String? ballImage;
}

/// The `lyrics` block of `skin.json`. A null colour is the app's own; only a
/// `list` or `dialog` skin sets the colour of the text.
class LyricsSpec {
  const LyricsSpec({
    required this.kind,
    this.font = LyricsSkinFont.sans,
    this.align,
    this.primary,
    this.darkPrimary,
    this.secondary,
    this.scene,
    this.list,
    this.dialog,
  });

  final LyricsSkinKind kind;
  final LyricsSkinFont font;

  /// Goes over the setting of the user; null leaves it.
  final LyricsSkinAlign? align;
  final SkinColor? primary;

  /// [primary] in a dark app; null: the same.
  final SkinColor? darkPrimary;
  final SkinColor? secondary;

  /// A `list` skin has exactly one of [scene] and [list].
  final LyricsScene? scene;
  final LyricsList? list;

  /// Set exactly when [kind] is [LyricsSkinKind.dialog].
  final LyricsDialog? dialog;
}
