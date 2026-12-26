import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../media/domain/cover_files.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_id.dart';
import '../../../playback/ui/track_cover.dart';
import '../../state/lyric_portrait_provider.dart';

/// Cells across the scene and across a portrait.
const int _sceneCells = 28;
const int _portraitCells = 16;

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
    return LayoutBuilder(
      builder: (context, box) {
        final side = math.max(box.maxWidth, box.maxHeight);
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
                      : (_sceneCells * side / box.maxWidth).round(),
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

/// The singer's picture in big cells: the whole picture the user gave the
/// artist, else the middle of the song's cover.
class DialogPortrait extends ConsumerWidget {
  const DialogPortrait({super.key, required this.trackId, required this.side});

  final TrackId trackId;
  final double side;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final portrait = ref.watch(lyricPortraitProvider(trackId));
    final artist = portrait.artist;
    const border = 4.0;
    final inner = math.max(0.0, side - 2 * border);
    final Widget picture;
    if (artist != null) {
      picture = KCover(
        image: FileImage(artist),
        size: inner,
        placeholderSeed: portrait.cover.seed,
        radius: BorderRadius.zero,
        decodePixels: _portraitCells,
        filterQuality: FilterQuality.none,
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
            decodePixels: (_portraitCells / _coverCut).round(),
            filterQuality: FilterQuality.none,
          ),
        ),
      );
    }
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primary,
          borderRadius: KRadius.md,
        ),
        child: Padding(
          padding: const EdgeInsets.all(border),
          child: ClipRRect(borderRadius: KRadius.sm, child: picture),
        ),
      ),
    );
  }
}
