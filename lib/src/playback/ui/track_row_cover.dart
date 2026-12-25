import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'song_playing_overlay.dart';

/// The cover of a track row: the [picture] and, over it, the playing mark of
/// the current track. Callers pass the row's state and never decide. The
/// number badge is not here: `KMediaCard` draws it.
class TrackRowCover extends StatelessWidget {
  const TrackRowCover({
    super.key,
    required this.picture,
    required this.current,
    this.selecting = false,
    this.selected = false,
    this.mark = true,
    this.radius = KMediaCard.coverRadius,
  });

  /// The cover picture; it gives the size.
  final Widget picture;

  /// The row's track is the playing one.
  final bool current;

  /// A multi-select is active.
  final bool selecting;

  /// The row is in the selection set.
  final bool selected;
  final BorderRadius radius;

  /// False on the current row that stopped with an error: no bars, no glyph.
  final bool mark;

  /// The playing mark shows only while no selection mark covers the cover.
  /// The row keeps its playing background either way.
  bool get showMark => mark && current && !selecting && !selected;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      picture,
      if (showMark) Positioned.fill(child: SongPlayingOverlay(radius: radius)),
    ],
  );
}
