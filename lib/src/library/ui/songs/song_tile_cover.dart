import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../media/domain/cover_files.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_info.dart';
import '../../../playback/ui/track_cover.dart';
import '../../../playback/ui/track_row_cover.dart';

/// The cover of a song row: the picture and the playing mark over it (the
/// number badge belongs to `KMediaCard`).
class SongTileCover extends StatelessWidget {
  const SongTileCover({
    super.key,
    required this.info,
    required this.current,
    this.selecting = false,
    this.selected = false,
    this.missing = false,
    this.mark = true,
  });

  final TrackInfo info;
  final bool current;

  /// A multi-select is active.
  final bool selecting;

  /// The row is in the selection set.
  final bool selected;

  /// The song's file is gone: a placeholder cover in place of the picture and
  /// no playing mark.
  final bool missing;

  /// See [TrackRowCover.mark].
  final bool mark;

  @override
  Widget build(BuildContext context) {
    const radius = KMediaCard.coverRadius;
    return TrackRowCover(
      picture: missing
          ? KCover(
              image: null,
              size: KMediaCard.coverSize,
              placeholderSeed: info.coverSeed,
              placeholderIcon: KIcons.musicOff,
              radius: radius,
            )
          : TrackCover(
              art: TrackArt.of(info),
              size: CoverSize.thumb,
              dimension: KMediaCard.coverSize,
              radius: radius,
            ),
      current: current && !missing,
      mark: mark,
      selecting: selecting,
      selected: selected,
    );
  }
}
