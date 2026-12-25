import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../../tokens/k_space.dart';
import 'now_playing_cover_box.dart';

/// Where the picture and the column of controls stand on a phone held
/// sideways. With [bleed] the picture is the left half of the window.
typedef NowPlayingSideLayout = ({Rect cover, Rect column, bool bleed});

/// What the phone Now Playing page draws sideways. [scrim] shades the status
/// bar over a full-bleed picture.
class NowPlayingSideParts {
  const NowPlayingSideParts({
    required this.layout,
    required this.column,
    required this.scrim,
  });

  final NowPlayingSideLayout layout;
  final Widget column;
  final Color scrim;
}

/// The least width of the column of controls.
const double _minColumn = 260;

/// The sideways layout for a column of controls at least [columnHeight] high;
/// null where the window is not a low landscape one or has no room, and the
/// page scrolls as upright.
NowPlayingSideLayout? nowPlayingSideLayout(
  BuildContext context, {
  required double columnHeight,
  required bool bleed,
}) {
  if (!isLowLandscape(context)) return null;
  final size = MediaQuery.sizeOf(context);
  final padding = MediaQuery.viewPaddingOf(context);
  final left = padding.left + KSpace.x4;
  final right = padding.right + KSpace.x4;
  final top = padding.top;
  final width = size.width - left - right;
  final height = size.height - top - math.max(padding.bottom, KSpace.x3);
  final side = [
    height,
    width * 0.42,
    width - KSpace.x4 - _minColumn,
    NowPlayingCoverBox.maxSide,
  ].reduce(math.min).floorToDouble();
  if (side < NowPlayingCoverBox.minSide || height < columnHeight) return null;
  final columnLeft = left + (bleed ? width * 0.46 : side) + KSpace.x4;
  final column = Rect.fromLTWH(
    columnLeft,
    top,
    size.width - right - columnLeft,
    height,
  );
  if (column.width < _minColumn) return null;
  return (
    cover: bleed
        ? Rect.fromLTWH(0, 0, (size.width / 2).floorToDouble(), size.height)
        : Rect.fromLTWH(left, top + (height - side) / 2, side, side),
    column: column,
    bleed: bleed,
  );
}
