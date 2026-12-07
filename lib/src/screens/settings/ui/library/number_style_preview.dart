import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Picture on a card of the "Number style" picker: three real [KMediaCard]
/// rows in [style], scaled to rows [rowHeight] high and as wide as the space
/// they get. Being the real row, it can never drift from the lists. Row 2 is
/// the current one and shows the playing bars at rest (no playback provider,
/// no animation), whatever plays.
class NumberStylePreview extends StatelessWidget {
  const NumberStylePreview({super.key, required this.style});

  final KRowNumberStyle style;

  /// Height of a row in the picture, and the gap between rows.
  static const double rowHeight = 34;
  static const double rowGap = 3;

  /// Height of the whole picture, whatever the card's width.
  static const double height = 3 * rowHeight + 2 * rowGap;

  // Popular English songs (sample data rule); "Too Late" is the current row.
  static const _rows = <({String title, String artist, String time})>[
    (title: 'Alone Again', artist: 'The Weeknd', time: '4:10'),
    (title: 'Too Late', artist: 'The Weeknd', time: '3:59'),
    (title: 'Hardest to Love', artist: 'The Weeknd', time: '3:31'),
  ];

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // A real row is taller than the picture's rows: one fixed scale shrinks the
    // card (without its list gap) to [rowHeight]. The rows are laid out as
    // wide as the card divided by that scale, so the picture is as wide as the
    // card and never taller.
    final realHeight =
        KMediaCard.extentOf(TextScaler.noScaling) - KMediaCard.gap;
    final scale = rowHeight / realHeight;
    return ExcludeSemantics(
      child: ExcludeFocus(
        child: IgnorePointer(
          child: MediaQuery(
            // A thumbnail keeps its text size; the card's name scales.
            data: media.copyWith(
              textScaler: TextScaler.noScaling,
              disableAnimations: true,
            ),
            child: KRowNumberStyleScope(
              style: style,
              // As wide as the card gives; as tall as the three rows.
              child: SizedBox(
                width: double.infinity,
                height: height,
                // Laid out [1 / scale] times larger, then scaled back down
                // from the top start corner: the rows end up as wide as the
                // card and [rowHeight] high. The extra height is empty.
                child: FractionallySizedBox(
                  widthFactor: 1 / scale,
                  heightFactor: 2 / scale,
                  alignment: AlignmentDirectional.topStart,
                  child: Transform.scale(
                    scale: scale,
                    alignment: AlignmentDirectional.topStart,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < _rows.length; i++) ...[
                          // A real row ends with its own list gap; the rest of
                          // the picture's gap comes from here.
                          if (i > 0)
                            SizedBox(height: rowGap / scale - KMediaCard.gap),
                          _row(i),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(int index) {
    final row = _rows[index];
    final current = index == 1;
    return KMediaCard(
      title: row.title,
      line2: row.artist,
      position: index + 1,
      current: current,
      style: KMediaCardStyle.card,
      // In cover style the bars come from the leading widget.
      leading: Stack(
        children: [
          KCover(
            image: null,
            size: KMediaCard.coverSize,
            placeholderSeed: row.title,
            radius: KMediaCard.coverRadius,
          ),
          if (current)
            const Positioned.fill(
              child: KPlayingOverlay(
                playing: true,
                radius: KMediaCard.coverRadius,
              ),
            ),
        ],
      ),
      top: Text(row.time),
    );
  }
}
