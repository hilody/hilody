import 'seekbar_spec.dart';

/// How a lyrics skin draws the lines (`lyrics.kind`).
enum LyricsSkinKind { chat, route, scene }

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

/// The `lyrics` block of `skin.json`. A null colour is the app's own; the
/// text colour is never the skin's.
class LyricsSpec {
  const LyricsSpec({
    required this.kind,
    this.font = LyricsSkinFont.sans,
    this.primary,
    this.secondary,
    this.scene,
  });

  final LyricsSkinKind kind;
  final LyricsSkinFont font;
  final SkinColor? primary;
  final SkinColor? secondary;

  /// Set exactly when [kind] is [LyricsSkinKind.scene].
  final LyricsScene? scene;
}
