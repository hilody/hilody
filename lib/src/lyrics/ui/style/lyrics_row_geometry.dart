import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

/// Where a row of a lyrics list stands: [rect] in the box of a layer drawn
/// under or over the list, or, for a row that is not built, the [side] of the
/// view it lies on.
typedef LyricsRowPlace = ({Rect? rect, KLocateSide side});

/// The place of row [index] inside [frame]. Only right once the frame has been
/// laid out, so a layer asks while it paints.
LyricsRowPlace lyricsRowPlace(
  int index, {
  required Map<int, BuildContext> built,
  required ListController list,
  required RenderBox frame,
}) {
  final row = built[index]?.findRenderObject();
  if (row is RenderBox && row.attached && row.hasSize) {
    final at = frame.globalToLocal(row.localToGlobal(Offset.zero));
    return (rect: at & row.size, side: KLocateSide.none);
  }
  final range = list.isAttached ? list.visibleRange : null;
  return (
    rect: null,
    side: range == null
        ? KLocateSide.none
        : index < range.$1
        ? KLocateSide.above
        : index > range.$2
        ? KLocateSide.below
        : KLocateSide.none,
  );
}
