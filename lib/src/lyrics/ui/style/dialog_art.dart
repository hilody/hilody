import 'dart:math' as math;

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

/// The middle share of a cover a portrait is cut from.
const double _coverCut = 0.6;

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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final portrait = ref.watch(lyricPortraitProvider(trackId));
    final artist = portrait.artist;
    final tall = height ?? side;
    final border = stands
        ? 0.0
        : (spec.place == DialogPlace.inside ? 3.0 : 4.0);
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
      final whole = inner / _coverCut;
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
            decodePixels: cells == 0 ? null : (cells / _coverCut).round(),
            filterQuality: quality,
          ),
        ),
      );
    }
    picture = SizedBox(
      width: wide,
      height: high,
      child: ClipRect(
        child: OverflowBox(maxWidth: inner, maxHeight: inner, child: picture),
      ),
    );
    if (spec.duotone case (final dark, final light)) {
      if (spec.hard) {
        picture = ColorFiltered(colorFilter: _threshold, child: picture);
      }
      picture = ColorFiltered(
        colorFilter: _twoTones(dark, light),
        child: picture,
      );
    }
    if (stands) {
      return ExcludeSemantics(
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => const RadialGradient(
            radius: .55,
            colors: [Colors.black, Colors.black, Colors.transparent],
            stops: [0, .62, 1],
          ).createShader(bounds),
          child: picture,
        ),
      );
    }
    final (outer, core) = switch (spec.shape) {
      DialogShape.square => (KRadius.md, KRadius.sm),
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

/// Black or white by how light a pixel is.
const _threshold = ColorFilter.matrix([
  15, 29.5, 5.5, 0, -6375, //
  15, 29.5, 5.5, 0, -6375, //
  15, 29.5, 5.5, 0, -6375, //
  0, 0, 0, 1, 0,
]);

/// The darkest pixel in [dark], the lightest in [light], the rest between.
ColorFilter _twoTones(int dark, int light) {
  List<double> row(int shift) {
    final from = (dark >> shift & 0xFF).toDouble();
    final step = (light >> shift & 0xFF) - from;
    return [step / 255 * .3, step / 255 * .59, step / 255 * .11, 0, from];
  }

  return ColorFilter.matrix([...row(16), ...row(8), ...row(0), 0, 0, 0, 1, 0]);
}
