import 'seekbar_spec.dart';

/// The longest sides of the pictures of a `dialog` skin, in pixels. A frame is
/// drawn at two pixels to the dp, a scene tile at three.
const int dialogFrameSide = 384;
const int dialogMarkSide = 96;
const int dialogSceneWidth = 1440;
const int dialogSceneHeight = 1560;

/// A scene tile in dp.
const double dialogTileWidth = 480;
const double dialogTileHeight = 520;

const int dialogLayerCap = 2;
const dialogSliceRange = (min: 8.0, max: 40.0);
const dialogDriftRange = (min: -8.0, max: 8.0);
const dialogCellsRange = (min: 8, max: 48);

enum DialogFrameEdge { stretch, repeat }

enum DialogPlace { inside, above, stand }

enum DialogShape { square, round, arch, soft }

/// The corners of the name box, the square portrait and the rows of lines
/// beside the box. The buttons are the app's.
enum DialogCorners { round, square }

/// The colours of one theme, as `0xRRGGBB`; a null accent is the words'.
typedef LyricsDialogColours = ({
  int background,
  int text,
  SkinColor? primary,
  SkinColor? secondary,
});

/// The frame drawn around the box: [slice] dp at each side of the picture, its
/// middle never drawn. The box is filled [inset] dp in from the outer edge.
typedef DialogFrame = ({
  String image,
  String? darkImage,
  double slice,
  double inset,
  DialogFrameEdge edge,
});

/// The mark at the end of a line; with neither [bob] nor [spin] it blinks.
typedef DialogMarkSpec = ({String image, SeekbarMotion? bob, bool spin});

/// Where and how the app's picture of the singer stands. [cells] 0 keeps it
/// smooth; [duotone] is the dark and light colour of a two tone picture.
typedef DialogPortraitSpec = ({
  DialogPlace place,
  DialogShape shape,
  int cells,
  (int, int)? duotone,
  bool hard,
});

/// The built-in style's portrait.
const DialogPortraitSpec dialogDefaultPortrait = (
  place: DialogPlace.above,
  shape: DialogShape.square,
  cells: 16,
  duotone: null,
  hard: false,
);

/// One layer of the scene, sliding [drift] dp each second of the song.
/// [pixelated] keeps its dots sharp when it is drawn larger.
typedef DialogLayer = ({
  String image,
  String? darkImage,
  double drift,
  bool pixelated,
});

/// What only a `dialog` skin says. Everything left out is the built-in's.
class LyricsDialog {
  const LyricsDialog({
    this.light,
    this.dark,
    this.frame,
    this.mark,
    this.portrait = dialogDefaultPortrait,
    this.scene = const [],
    this.corners = DialogCorners.round,
  });

  /// Null: the app's colours; [dark] null: [light] in both themes.
  final LyricsDialogColours? light;
  final LyricsDialogColours? dark;
  final DialogFrame? frame;
  final DialogMarkSpec? mark;
  final DialogPortraitSpec portrait;
  final List<DialogLayer> scene;
  final DialogCorners corners;

  /// Every picture it names.
  Set<String> get images => {
    if (frame case final frame?) ...[frame.image, ?frame.darkImage],
    ?mark?.image,
    for (final layer in scene) ...[layer.image, ?layer.darkImage],
  };
}
