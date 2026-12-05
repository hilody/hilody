import 'dart:math' as math;

import 'package:kanaru_ui/kanaru_ui.dart';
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
        (context, w, h) {
          final side = math.max(w, h);
          // TrackCover draws a square; the tile crops it to w x h.
          return ClipRect(
            child: OverflowBox(
              minWidth: side,
              maxWidth: side,
              minHeight: side,
              maxHeight: side,
              child: TrackCover(
                art: art,
                size: size,
                dimension: side,
                radius: BorderRadius.zero,
              ),
            ),
          );
        },
    ],
  );
}
