import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../tokens/k_icon_size.dart';

/// Share of the body that the track column takes, and its limits.
const double splitColumnShare = 0.42;
const double splitColumnMinWidth = 300;
const double splitColumnMaxWidth = 600;

/// Air left and right of the track column's content, and above and below it.
const EdgeInsets splitColumnPadding = EdgeInsets.symmetric(
  horizontal: 24,
  vertical: 16,
);

/// The cover is never larger than this, however much room there is, nor
/// smaller than [splitCoverMinSide].
const double splitCoverMaxSide = 500;
const double splitCoverMinSide = 96;

/// Gaps between the cover, the text and the seek slot, and between the time
/// row and the transport row. The time row sits right under the seek slot.
const double splitCoverGap = 24;
const double splitSeekGap = 16;
const double splitTransportGap = 4;

/// Gap above the artist line and above the album line.
const double splitLineGap = 8;

/// A line of the artist or album: text, or the 20 dp icon beside it.
const double splitLineIconSize = KIconSize.sm;

/// Height of the transport row: the 48 dp play disc with room around it.
const double splitTransportHeight = 52;

/// Title lines reserved under the cover whether or not the title wraps.
const int splitTitleLines = 2;

/// Width of the track column in a body [bodyWidth] wide: 42 %, clamped to
/// 300..600.
double splitColumnWidth(double bodyWidth) => (bodyWidth * splitColumnShare)
    .clamp(splitColumnMinWidth, splitColumnMaxWidth);

/// Length of the seek band in every view mode: the inner width of the split
/// column. The strip of the lyrics-only view and the cover-only view use the
/// same length.
double splitSeekWidth(double bodyWidth) =>
    splitColumnWidth(bodyWidth) - splitColumnPadding.horizontal;

/// Air left and right of the cover-only body, and the narrowest the block
/// under the cover is (it is wider than the cover so the title has room).
const double coverOnlySideMargin = 32;
const double coverOnlyBlockMinWidth = 560;

/// Side of the cover in the cover-only body: as large as the height allows
/// after the fixed [reserve], no larger than the width less the side margins
/// (no 500 cap), never under 96.
double coverOnlySide({
  required double bodyWidth,
  required double bodyHeight,
  required double reserve,
}) {
  final byHeight = bodyHeight - reserve - splitColumnPadding.vertical;
  final byWidth = bodyWidth - 2 * coverOnlySideMargin;
  return math.min(byWidth, byHeight).clamp(splitCoverMinSide, double.infinity);
}

/// Width of the block that holds the cover and the title in the cover-only
/// body: [coverOnlyBlockMinWidth] or the cover, whichever is wider, within the
/// side margins.
double coverOnlyBlockWidth({required double bodyWidth, required double side}) =>
    math.min(
      bodyWidth - 2 * coverOnlySideMargin,
      math.max(side, coverOnlyBlockMinWidth),
    );

/// Height of [lines] lines of [style] under [scaler]. Flutter's default line
/// height (1.2) when the style sets none; the text engine rounds each line up
/// to a whole dp, so the estimate does too.
double splitTextHeight(
  TextScaler scaler,
  TextStyle? style,
  int lines, {
  double fallbackSize = 14,
}) {
  final size = style?.fontSize ?? fallbackSize;
  final line = (scaler.scale(size) * (style?.height ?? 1.2)).ceilToDouble();
  return line * lines;
}

/// Height the text under the cover always takes: two title lines, an artist
/// line and an album line, whether or not the song has them. Reserved, so the
/// cover and the controls stay where they are when a title wraps or the album
/// arrives late.
double splitTextReserve(
  TextScaler scaler, {
  required TextStyle? titleStyle,
  required TextStyle? lineStyle,
}) {
  final line = math.max(
    splitLineIconSize,
    splitTextHeight(scaler, lineStyle, 1, fallbackSize: 16),
  );
  return splitTextHeight(
        scaler,
        titleStyle,
        splitTitleLines,
        fallbackSize: 26,
      ) +
      splitLineGap +
      line +
      splitLineGap +
      line;
}

/// The seek slot, the time row and the transport row with the gap between the
/// last two: what stays at the bottom of the track column. [seekHeight] is the
/// seek slot's and [timeRowHeight] the time row's (it grows with the text
/// scale).
double splitControlsHeight({
  required double seekHeight,
  required double timeRowHeight,
}) => seekHeight + timeRowHeight + splitTransportGap + splitTransportHeight;

/// Everything under the cover that has a fixed height.
double splitReserve(
  TextScaler scaler, {
  required TextStyle? titleStyle,
  required TextStyle? lineStyle,
  required double seekHeight,
  required double timeRowHeight,
}) =>
    splitCoverGap +
    splitTextReserve(scaler, titleStyle: titleStyle, lineStyle: lineStyle) +
    splitSeekGap +
    splitControlsHeight(seekHeight: seekHeight, timeRowHeight: timeRowHeight);

/// Distance from the bottom of the cover-only body to the top of its seek
/// band: where anything that must not cover the controls (a notice) stops.
///
/// The block (cover plus [reserve], [controlsHeight] of it at the bottom) is
/// centred between the column's vertical padding; one taller than that room
/// is scaled down to it (the controls with it), and one shorter (the cover is
/// held back by the width) leaves room under it. Both are counted here, so
/// the answer follows the layout and not a sum that holds only when the block
/// fills the body.
double coverOnlyControlsInset({
  required double bodyWidth,
  required double bodyHeight,
  required double reserve,
  required double controlsHeight,
}) {
  final side = coverOnlySide(
    bodyWidth: bodyWidth,
    bodyHeight: bodyHeight,
    reserve: reserve,
  );
  final blockHeight = side + reserve;
  final room = math.max(0.0, bodyHeight - splitColumnPadding.vertical);
  final scale = blockHeight > room ? room / blockHeight : 1.0;
  final below = (room - blockHeight * scale) / 2;
  return splitColumnPadding.vertical / 2 + below + controlsHeight * scale;
}

/// Side of the cover for a column [innerWidth] wide in a body [bodyHeight]
/// high: the narrowest of the width, 500 and what the fixed reserve leaves,
/// never under 96.
double splitCoverSide({
  required double innerWidth,
  required double bodyHeight,
  required double reserve,
}) {
  final byHeight = bodyHeight - reserve - splitColumnPadding.vertical;
  return math
      .min(math.min(innerWidth, splitCoverMaxSide), byHeight)
      .clamp(splitCoverMinSide, double.infinity);
}
