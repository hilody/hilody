import 'dart:math' as math;

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/domain/package/lyrics_code_read.dart'
    show codeSideContrast, codeTextContrast;
import '../../../plugins/domain/package/lyrics_dialog_read.dart'
    show dialogGrounds, dialogRowAlpha;
import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../../plugins/domain/package/skin_contrast.dart';
import '../../state/lyrics_code_art_provider.dart';
import 'lyrics_skin_paint.dart';

/// How a face sets the words of the box: their size against that of the app's
/// font, their weight, the height of a row against the size, and how far its
/// stacked marks rise above that row, against the size too.
typedef DialogType = ({
  double scale,
  FontWeight weight,
  double height,
  double over,
});

/// The app's own setting of the words.
const DialogType _appType = (
  scale: 1,
  weight: FontWeight.w700,
  height: 1.4,
  over: 0,
);

/// Rows of 29 dp at the phone's line size for the faces the skins are drawn in.
DialogType dialogType(LyricsSkinFont font) => switch (font) {
  LyricsSkinFont.vt323 => (
    scale: 1.3,
    weight: FontWeight.w400,
    height: 29 / 26,
    over: 0.24,
  ),
  LyricsSkinFont.alegreya => (
    scale: 1.12,
    weight: FontWeight.w600,
    height: 29 / 22.4,
    over: 0.08,
  ),
  LyricsSkinFont.itim => (
    scale: 1.08,
    weight: FontWeight.w400,
    height: 29 / 21.6,
    over: 0.08,
  ),
  LyricsSkinFont.xanhMono => (
    scale: 1,
    weight: FontWeight.w400,
    height: 1.4,
    over: 0,
  ),
  LyricsSkinFont.sans ||
  LyricsSkinFont.serif ||
  LyricsSkinFont.mono ||
  LyricsSkinFont.jetbrainsMono ||
  LyricsSkinFont.plexMono ||
  LyricsSkinFont.mplusCode => _appType,
};

/// How solid the oldest row of the column is in the built-in style, and in a
/// skin, whose ground is its own.
const double _oldest = 0.55;
const double _skinOldest = 0.68;

/// The colours of a skin in one theme. [unsung] and [oldest]: how far the part
/// not sung yet, and the oldest row, may fade and still read.
typedef DialogPalette = ({
  Color box,
  Color ink,
  Color sub,
  Color name,
  double unsung,
  double oldest,
  double row,
});

/// Room around the words of the box and where its mark and page number stand,
/// from the edges of the frame.
typedef DialogInsets = ({
  double side,
  double top,
  double markSide,
  double markFoot,
  double pageFoot,
});

/// A frame thicker than the built-in's pushes everything in, clear of its
/// strokes.
DialogInsets dialogInsets(DialogFrame? frame) {
  final side = math.max(18.0, (frame?.slice ?? 0) * .75);
  final lift = (side - 18) * 2;
  return (
    side: side,
    top: math.max(20.0, side),
    // The built-in's mark stands nearer the edge than its words.
    markSide: side == 18 ? 16 : side,
    markFoot: 6 + lift,
    pageFoot: 4 + lift,
  );
}

/// Everything a `dialog` skin changes in how the style is drawn. The built-in
/// style is the one that changes nothing.
class DialogDrawing {
  const DialogDrawing({
    this.skin,
    this.spec = const LyricsDialog(),
    this.type = _appType,
  });

  factory DialogDrawing.of(LyricsSpec? skin) => skin?.dialog == null
      ? const DialogDrawing()
      : DialogDrawing(
          skin: skin,
          spec: skin!.dialog!,
          type: dialogType(skin.font),
        );

  /// The installed spec, by which its files are found.
  final LyricsSpec? skin;
  final LyricsDialog spec;
  final DialogType type;

  /// A skin's rows are set as its box is; the built-in's are lighter.
  FontWeight get rowWeight => skin == null ? FontWeight.w600 : type.weight;

  /// The small rows grow less than the words.
  double get subScale => math.min(type.scale, 1.2);

  /// The corners of a skin that asks for square ones; null keeps the app's.
  BorderRadius? get corner => spec.corners == DialogCorners.square
      ? const BorderRadius.all(Radius.circular(2))
      : null;

  /// A layer of the scene slides, so the song's time has to be followed.
  bool get drifts => spec.scene.any((layer) => layer.drift != 0);

  /// The pictures shown in the theme of [brightness], to be decoded.
  /// [grow]: how much larger than its tile the scene may be drawn.
  List<LyricsArtRequest> art(Brightness brightness, {double grow = 1}) {
    final dark = brightness == Brightness.dark;
    String pick(String light, String? other) => dark ? other ?? light : light;
    return [
      if (spec.frame case final frame?)
        // At their own size: the frame is cut by pixels.
        (
          path: pick(frame.image, frame.darkImage),
          width: dialogFrameSide.toDouble(),
          height: dialogFrameSide.toDouble(),
          full: true,
        ),
      if (spec.mark case final mark?)
        (
          path: mark.image,
          width: dialogMarkSide.toDouble(),
          height: dialogMarkSide.toDouble(),
          full: true,
        ),
      for (final layer in spec.scene)
        (
          path: pick(layer.image, layer.darkImage),
          width: dialogTileWidth * grow,
          height: dialogTileHeight * grow,
          full: false,
        ),
    ];
  }

  /// Null: the colours are the theme's.
  DialogPalette? palette(ColorScheme scheme) {
    final colours = scheme.brightness == Brightness.dark
        ? spec.dark ?? spec.light
        : spec.light;
    if (colours == null) return null;
    Color rgb(int value) => Color(0xFF000000 | value);
    final box = rgb(colours.background);
    final ink = rgb(colours.text);

    /// How solid [ink] has to be on the box to read at [least], from [from].
    double faded(double from, double least) {
      var alpha = from;
      while (alpha < 1 &&
          contrastRatio(
                Color.alphaBlend(ink.withValues(alpha: alpha), box),
                box,
              ) <
              least) {
        alpha += 0.02;
      }
      return alpha > 1 ? 1 : alpha;
    }

    // The reader cannot know what a theme role is.
    final primary = lyricsSkinColour(colours.primary, scheme);
    final name =
        primary != null && contrastRatio(primary, box) >= codeSideContrast
        ? primary
        : ink;
    return (
      box: box,
      ink: ink,
      sub: Color.alphaBlend(ink.withValues(alpha: faded(.85, 4.5)), box),
      name: name,
      unsung: faded(.72, 3),
      oldest: faded(_skinOldest, 3),
      // A ground on which nothing reads over every scene: no scene shows
      // through the rows.
      row:
          lowestContrast(colours.text, dialogGrounds(colours.background)) >=
              codeTextContrast
          ? dialogRowAlpha
          : 1,
    );
  }

  /// [child] on the colours of the skin.
  Widget themed(Widget child) {
    return Builder(
      builder: (context) {
        final theme = Theme.of(context);
        final found = palette(theme.colorScheme);
        if (found == null) return child;
        final onName = lyricsSkinInk(found.name);
        return Theme(
          data: theme.copyWith(
            colorScheme: theme.colorScheme.copyWith(
              surface: found.box,
              surfaceContainerHigh: found.box,
              secondaryContainer: found.box,
              onSurface: found.ink,
              onSecondaryContainer: found.ink,
              onSurfaceVariant: found.sub,
              primary: found.name,
              onPrimary: onName,
            ),
          ),
          child: child,
        );
      },
    );
  }

  double oldestRow(ColorScheme scheme) => palette(scheme)?.oldest ?? _oldest;

  /// How solid the rows over the scene are.
  double rowAlpha(ColorScheme scheme) => palette(scheme)?.row ?? dialogRowAlpha;
}
