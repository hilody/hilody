import 'package:material_ui/material_ui.dart';

import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../../plugins/domain/package/lyrics_list_read.dart'
    show codeSideContrast, codeTextContrast;
import '../../domain/lyrics.dart';
import '../deck_ground.dart' show deckGroundCorners;
import '../lyrics_text_styles.dart' show LyricsDimFloor;
import 'code_ground.dart';
import 'code_skin.dart';
import 'list_look.dart';
import 'lyrics_skin_paint.dart';
import 'lyric_rows.dart';
import 'lyrics_style_look.dart';

/// The plain list with what a `list` skin declares; what it says nothing of
/// stays as the list draws it.
class ListSkinLook extends ListLyricsLook {
  ListSkinLook(this.lines, this.skin)
    : drawing = CodeDrawing.of(skin),
      super(align: skin.align);

  final List<LyricLine> lines;
  final LyricsSpec skin;

  /// Its ground, texture and colours, read as a typed skin's are.
  final CodeDrawing drawing;

  // Only a ground of the skin's own is known well enough to hold the words to.
  @override
  double unsung(double place, ColorScheme scheme) {
    final palette = drawing.palette(scheme);
    if (palette == null) return place;
    return skinOpacity(
      palette.text,
      [...palette.measured, ?palette.line],
      from: place,
      least: codeTextContrast,
    );
  }

  /// The words of a line, a sung one and the others, as faint as they may be.
  @override
  Widget row(BuildContext context, LyricsRowParts parts) {
    final theme = Theme.of(context);
    final palette = drawing.palette(theme.colorScheme);
    if (palette == null) return super.row(context, parts);
    double faintest(Color colour) =>
        skinOpacity(colour, palette.measured, from: 0, least: codeSideContrast);
    final floor = theme.extension<LyricsDimFloor>()?.alpha ?? 0;
    final words = faintest(palette.text);
    final comment = parts.phase == LyricPhase.current
        ? palette.comment
        : palette.comment.withValues(alpha: faintest(palette.comment));
    return Theme(
      data: theme.copyWith(
        extensions: [
          ...theme.extensions.values,
          LyricsDimFloor(words > floor ? words : floor, colour: comment),
        ],
      ),
      child: Builder(builder: (context) => super.row(context, parts)),
    );
  }

  @override
  Widget backdrop(Widget view) => _SkinGround(look: this, child: view);

  @override
  Widget stillPicture(Widget lines) => backdrop(lines);

  @override
  Widget frame(LyricsStage stage, Widget Function(double height) list) =>
      backdrop(list(stage.height));

  // The deck paints the ground, to the edges of the screen.
  @override
  Widget deckStage(LyricsStage stage, Widget Function(double height) list) =>
      list(stage.height);

  @override
  Widget plainFrame(double side, Widget Function(double? end) list) =>
      backdrop(list(null));

  @override
  Widget deckGround(Widget page) =>
      _SkinGround(look: this, corners: deckGroundCorners, child: page);
}

/// [child] on the ground of the skin, the accent of the theme turned into the
/// skin's; without a ground of its own, the accent alone over the app's.
class _SkinGround extends StatelessWidget {
  const _SkinGround({
    required this.look,
    this.corners = BorderRadius.zero,
    required this.child,
  });

  final ListSkinLook look;
  final BorderRadius corners;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = look.drawing.palette(scheme);
    if (palette == null) {
      if (lyricsSkinPrimary(look.skin, scheme) == null) return child;
      return lyricsSkinTrack(
        look.skin,
        (context, tracked) => Theme(
          data: Theme.of(context).copyWith(colorScheme: tracked),
          child: child,
        ),
      );
    }
    return CodeGround(
      drawing: look.drawing,
      corners: corners,
      child: Builder(
        builder: (context) {
          final theme = Theme.of(context);
          return Theme(
            data: theme.copyWith(
              colorScheme: theme.colorScheme.copyWith(primary: palette.accent),
              extensions: [
                ...theme.extensions.values,
                LyricsDimFloor(
                  theme.extension<LyricsDimFloor>()?.alpha ?? 0,
                  colour: palette.comment,
                ),
              ],
            ),
            child: child,
          );
        },
      ),
    );
  }
}
