import 'package:material_ui/material_ui.dart';

import 'now_playing_split_geometry.dart';
import 'now_playing_split_layout.dart';

/// The cover-only body of the desktop Now Playing: one column as wide as the
/// body, holding a cover as large as the height allows and the same text,
/// seek band, time row and transport row as the split column.
///
/// The cover and the title sit in a block at least [coverOnlyBlockMinWidth]
/// wide; the seek band, the time row and the transport row keep the length
/// they have in every view mode ([splitSeekWidth]), centred in it. A block too
/// narrow for that length (a very narrow body) shortens it.
class NowPlayingCoverOnlyLayout extends StatelessWidget {
  const NowPlayingCoverOnlyLayout({
    super.key,
    required this.columnBuilder,
    required this.titleStyle,
    required this.lineStyle,
    required this.seekHeight,
  });

  /// Builds the column for the given [SplitMetrics].
  final Widget Function(BuildContext context, SplitMetrics metrics)
  columnBuilder;
  final TextStyle? titleStyle;
  final TextStyle? lineStyle;

  /// Height of the seek slot.
  final double seekHeight;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final reserve = splitReserveIn(
          context,
          titleStyle: titleStyle,
          lineStyle: lineStyle,
          seekHeight: seekHeight,
        );
        final side = coverOnlySide(
          bodyWidth: box.maxWidth,
          bodyHeight: box.maxHeight,
          reserve: reserve,
        );
        final block = coverOnlyBlockWidth(bodyWidth: box.maxWidth, side: side);
        return columnBuilder(
          context,
          SplitMetrics(
            columnWidth: box.maxWidth,
            blockWidth: block,
            seekWidth: splitSeekWidth(box.maxWidth).clamp(0, block).toDouble(),
            coverSide: side,
            blockHeight: side + reserve,
          ),
        );
      },
    );
  }
}
