import 'dart:math' as math;

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../media/domain/cover_files.dart';
import '../../../media/domain/track_art.dart';
import '../../../playback/ui/track_cover.dart';

/// The automatic cover of a collection page from 1 to 4 pictures ([covers],
/// local first, then plugin songs): the single [TrackCover] of one, a [KCoverMosaic] of 2 to 4, else (none) the placeholder cover of
/// [seed]. Shared by the playlist and History heroes.
///
/// [size] is the cover file to decode for the tiles; see
/// `playlistCoverFileSize`. The result is the cover itself, not a wrapper, so
/// a caller can wrap or inspect it directly.
Widget autoCoverArt({
  required List<TrackArt> covers,
  required String seed,
  required CoverSize size,
  required double dimension,
  required BorderRadius radius,
}) {
  // Every picture takes the collection's seed for its placeholder.
  final arts = [for (final c in covers.take(4)) c.withSeed(seed)];
  if (arts.length < 2) {
    return TrackCover(
      art: arts.firstOrNull ?? TrackArt.local(coverKey: null, seed: seed),
      size: size,
      dimension: dimension,
      radius: radius,
    );
  }
  return KCoverMosaic(
    size: dimension,
    radius: radius,
    tiles: [
      for (final art in arts)
        coverMosaicTile(
          (side) => TrackCover(
            art: art,
            size: size,
            dimension: side,
            radius: BorderRadius.zero,
          ),
        ),
    ],
  );
}

/// A [KCoverMosaic] tile from a square [cover] of a given side, cropped to
/// the tile's width x height.
KCoverTileBuilder coverMosaicTile(Widget Function(double side) cover) =>
    (context, w, h) {
      final side = math.max(w, h);
      return ClipRect(
        child: OverflowBox(
          minWidth: side,
          maxWidth: side,
          minHeight: side,
          maxHeight: side,
          child: cover(side),
        ),
      );
    };

/// The picture of a selection: the covers of its first songs ([arts], 1 to 4,
/// in selection order). Unlike [autoCoverArt] every tile keeps its own seed. A
/// small tile with no picture (none, not loaded or broken) is its plain pastel
/// colour, without the note icon.
Widget selectionCoverArt({
  required List<TrackArt> arts,
  required double dimension,
}) {
  const radius = BorderRadius.all(Radius.circular(10));
  if (arts.length == 1) {
    return TrackCover(
      art: arts.single,
      size: CoverSize.thumb,
      dimension: dimension,
      radius: radius,
    );
  }
  return KCoverMosaic(
    size: dimension,
    radius: radius,
    gap: KSpace.x1 / 2,
    tiles: [
      for (final art in arts.take(4))
        coverMosaicTile(
          (side) => Builder(
            builder: (context) => ColoredBox(
              color: KCoverPlaceholderColors.of(
                art.seed,
                Theme.of(context).brightness,
              ).fill,
              child: TrackCover(
                art: art,
                size: CoverSize.thumb,
                dimension: side,
                radius: BorderRadius.zero,
                blankUntilImage: true,
              ),
            ),
          ),
        ),
    ],
  );
}
