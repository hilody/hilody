import 'package:material_ui/material_ui.dart';

import 'k_time_row.dart';
import 'now_playing_split_geometry.dart';

/// What the track column needs to lay itself out in the split body.
class SplitMetrics {
  const SplitMetrics({
    required this.columnWidth,
    required this.blockWidth,
    required this.seekWidth,
    required this.coverSide,
    required this.blockHeight,
  });

  /// Whole column, padding included.
  final double columnWidth;

  /// Width of the cover and the title block.
  final double blockWidth;

  /// Width of the seek band, the time row and the transport row. Equal to
  /// [blockWidth] in the split body; the same length in every view mode.
  final double seekWidth;
  final double coverSide;

  /// Height of the fixed block: the cover plus everything reserved below it.
  final double blockHeight;
}

/// Everything under the cover that has a fixed height, at the current text
/// scale; shared by the split and the cover-only layouts.
double splitReserveIn(
  BuildContext context, {
  required TextStyle? titleStyle,
  required TextStyle? lineStyle,
  required double seekHeight,
}) => splitReserve(
  MediaQuery.textScalerOf(context),
  titleStyle: titleStyle,
  lineStyle: lineStyle,
  seekHeight: seekHeight,
  timeRowHeight: KTimeRow.heightFor(context),
);

/// The split body of the desktop Now Playing: the track column on the left
/// (42 % of the body, 300..600) and the side pane filling the rest. The cover
/// size comes from the body's height and a fixed reserve for the text, the
/// seek slot, the time row and the transport row, so nothing moves when a
/// title wraps. The numbers are the old app's.
class NowPlayingSplitLayout extends StatelessWidget {
  const NowPlayingSplitLayout({
    super.key,
    required this.columnBuilder,
    required this.pane,
    required this.titleStyle,
    required this.lineStyle,
    required this.seekHeight,
  });

  /// Builds the track column for the given [SplitMetrics].
  final Widget Function(BuildContext context, SplitMetrics metrics)
  columnBuilder;
  final Widget pane;

  /// Style of the title (the reserve counts two lines of it) and of the
  /// artist and album lines.
  final TextStyle? titleStyle;
  final TextStyle? lineStyle;

  /// Height of the seek slot.
  final double seekHeight;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final columnWidth = splitColumnWidth(box.maxWidth);
        final inner = columnWidth - splitColumnPadding.horizontal;
        final reserve = splitReserveIn(
          context,
          titleStyle: titleStyle,
          lineStyle: lineStyle,
          seekHeight: seekHeight,
        );
        final side = splitCoverSide(
          innerWidth: inner,
          bodyHeight: box.maxHeight,
          reserve: reserve,
        );
        return Row(
          children: [
            SizedBox(
              width: columnWidth,
              child: columnBuilder(
                context,
                SplitMetrics(
                  columnWidth: columnWidth,
                  blockWidth: inner,
                  seekWidth: inner,
                  coverSide: side,
                  blockHeight: side + reserve,
                ),
              ),
            ),
            Expanded(child: pane),
          ],
        );
      },
    );
  }
}
