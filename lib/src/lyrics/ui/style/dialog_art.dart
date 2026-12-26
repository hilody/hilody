import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../media/domain/cover_files.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_id.dart';
import '../../../playback/ui/track_cover.dart';
import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../state/lyric_portrait_provider.dart';

/// Cells across the scene.
const int _sceneCells = 28;

const double _blur = 40;

/// The cover of the playing song behind the box: in big cells, or blurred
/// where the area is wide, under a wash of the ground.
class DialogScene extends StatelessWidget {
  const DialogScene({super.key, required this.art, required this.wide});

  final TrackArt art;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    return KAreaBuilder(
      builder: (context, area) {
        final side = math.max(area.width, area.height);
        if (side <= 0) return const SizedBox.shrink();
        return ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              OverflowBox(
                maxWidth: side,
                maxHeight: side,
                child: TrackCover(
                  art: art,
                  size: CoverSize.full,
                  dimension: side,
                  radius: BorderRadius.zero,
                  // Cells across the area, not across the square.
                  decodePixels: wide
                      ? null
                      : (_sceneCells * side / area.width).round(),
                  filterQuality: FilterQuality.none,
                  blurSigma: wide ? _blur : null,
                ),
              ),
              ColoredBox(color: surface.withValues(alpha: wide ? .6 : .26)),
            ],
          ),
        );
      },
    );
  }
}

/// The singer's picture: the whole picture the user gave the artist, else the
/// middle of the song's cover, cut and coloured as [spec] says.
class DialogPortrait extends ConsumerWidget {
  const DialogPortrait({
    super.key,
    required this.trackId,
    required this.side,
    this.height,
    this.spec = dialogDefaultPortrait,
    this.inside = false,
    this.stands = false,
    this.corner,
  });

  final TrackId trackId;
  final double side;

  /// Null: as tall as it is wide.
  final double? height;
  final DialogPortraitSpec spec;

  /// Inside the frame, where a soft edge is a round corner.
  final bool inside;

  /// Stands behind the box: no ring, its edge fading out.
  final bool stands;

  /// In place of the corners of a `square` picture.
  final BorderRadius? corner;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final portrait = ref.watch(lyricPortraitProvider(trackId));
    final artist = portrait.artist;
    final tall = height ?? side;
    // Nothing yet: the cover would flash where the singer is about to stand.
    if (portrait.searching && spec.place == DialogPlace.stand) {
      return SizedBox(width: side, height: tall);
    }
    final border = DialogPortraitFrame.borderOf(spec, stands: stands);
    final wide = math.max(0.0, side - 2 * border);
    final high = math.max(0.0, tall - 2 * border);
    final inner = math.max(wide, high);
    final cells = spec.cells;
    final decode = cells == 0 ? null : cells;
    final quality = cells == 0 ? FilterQuality.medium : FilterQuality.none;
    Widget picture;
    if (artist != null) {
      picture = KCover(
        image: FileImage(artist),
        size: inner,
        placeholderSeed: portrait.cover.seed,
        radius: BorderRadius.zero,
        decodePixels: decode,
        filterQuality: quality,
      );
    } else {
      final whole = inner / portraitCoverCut;
      picture = SizedBox.square(
        dimension: inner,
        child: OverflowBox(
          maxWidth: whole,
          maxHeight: whole,
          child: TrackCover(
            art: portrait.cover,
            size: CoverSize.full,
            dimension: whole,
            radius: BorderRadius.zero,
            decodePixels: cells == 0
                ? null
                : (cells / portraitCoverCut).round(),
            filterQuality: quality,
          ),
        ),
      );
    }
    return DialogPortraitFrame(
      picture: picture,
      tones: spec.duotone == null
          ? null
          : ref.watch(portraitTonesProvider(trackId)).value,
      side: side,
      height: height,
      spec: spec,
      stands: stands,
      inside: inside,
      corner: corner,
    );
  }
}

/// [picture], a square of the longer side, cut, coloured and ringed as [spec]
/// says a picture [side] wide is.
class DialogPortraitFrame extends StatelessWidget {
  const DialogPortraitFrame({
    super.key,
    required this.picture,
    required this.side,
    this.height,
    this.tones,
    this.spec = dialogDefaultPortrait,
    this.inside = false,
    this.stands = false,
    this.corner,
  });

  final Widget picture;
  final double side;
  final double? height;

  /// Of the picture, for two tones; null while they are not known.
  final PictureTones? tones;
  final DialogPortraitSpec spec;
  final bool inside;
  final bool stands;
  final BorderRadius? corner;

  /// The ring around a picture [side] wide; standing, the clear edge inside
  /// its fade.
  static double borderOf(DialogPortraitSpec spec, {required bool stands}) =>
      // A picture that reached the bounds of the mask would leave a hairline
      // where a pixel is shared.
      stands ? 1 : (spec.place == DialogPlace.inside ? 3 : 4);

  @override
  Widget build(BuildContext context) {
    final border = borderOf(spec, stands: stands);
    final wide = math.max(0.0, side - 2 * border);
    final high = math.max(0.0, (height ?? side) - 2 * border);
    final inner = math.max(wide, high);
    var picture = this.picture;
    picture = SizedBox(
      width: wide,
      height: high,
      child: ClipRect(
        child: OverflowBox(maxWidth: inner, maxHeight: inner, child: picture),
      ),
    );
    if (spec.duotone case (final dark, final light)) {
      final tones = this.tones ?? const (low: 0.0, mid: 127.5, high: 255.0);
      picture = ColorFiltered(
        colorFilter: dialogGreyFilter(tones, hard: spec.hard),
        child: picture,
      );
      picture = ColorFiltered(
        colorFilter: _twoTones(dark, light),
        child: picture,
      );
    }
    if (stands) {
      return ExcludeSemantics(
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          // An oval that has faded out before it reaches any side.
          shaderCallback: (bounds) => ui.Gradient.radial(
            Offset.zero,
            1,
            const [Colors.black, Colors.black, Colors.transparent],
            const [0, .62, 1],
            TileMode.clamp,
            Float64List.fromList([
              bounds.width * .5, 0, 0, 0, //
              0, bounds.height * .56, 0, 0, //
              0, 0, 1, 0, //
              bounds.width * .5, bounds.height * .56, 0, 1,
            ]),
          ),
          child: Padding(padding: EdgeInsets.all(border), child: picture),
        ),
      );
    }
    final (outer, core) = switch (spec.shape) {
      DialogShape.square => (corner ?? KRadius.md, corner ?? KRadius.sm),
      DialogShape.round => (
        BorderRadius.circular(side),
        BorderRadius.circular(side),
      ),
      DialogShape.arch => (
        BorderRadius.vertical(top: Radius.circular(side / 2)),
        BorderRadius.vertical(top: Radius.circular(side / 2 - border)),
      ),
      DialogShape.soft => (
        BorderRadius.circular(inside ? 14 : 12),
        BorderRadius.circular(inside ? 11 : 8),
      ),
    };
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primary,
          borderRadius: outer,
        ),
        child: Padding(
          padding: EdgeInsets.all(border),
          child: ClipRRect(borderRadius: core, child: picture),
        ),
      ),
    );
  }
}

/// Grey by how light a pixel is against [tones]: black or white about the
/// middle one with [hard], else stretched from the low one to the high one.
ColorFilter dialogGreyFilter(PictureTones tones, {required bool hard}) {
  final from = hard ? tones.mid : tones.low;
  final gain = hard ? 50.0 : 255 / math.max(1.0, tones.high - tones.low);
  final row = [.3 * gain, .59 * gain, .11 * gain, 0.0, -from * gain];
  return ColorFilter.matrix([...row, ...row, ...row, 0, 0, 0, 1, 0]);
}

/// The darkest pixel in [dark], the lightest in [light], the rest between.
ColorFilter _twoTones(int dark, int light) {
  List<double> row(int shift) {
    final from = (dark >> shift & 0xFF).toDouble();
    final step = (light >> shift & 0xFF) - from;
    return [step / 255 * .3, step / 255 * .59, step / 255 * .11, 0, from];
  }

  return ColorFilter.matrix([...row(16), ...row(8), ...row(0), 0, 0, 0, 1, 0]);
}
