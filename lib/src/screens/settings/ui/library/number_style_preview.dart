import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Picture on a card of the "Number style" picker: three small rows
/// ([KMiniMediaRow]) in [style], [rowHeight] high with [rowGap] between, as
/// wide as the space they get. Row 2 is the current one and shows the playing
/// bars at rest (no playback provider, no animation), whatever plays.
class NumberStylePreview extends StatelessWidget {
  const NumberStylePreview({super.key, required this.style});

  final KRowNumberStyle style;

  /// Height of a row in the picture, and the gap between rows.
  static const double rowHeight = KMiniMediaRow.height;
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
    return ExcludeSemantics(
      child: ExcludeFocus(
        child: IgnorePointer(
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < _rows.length; i++) ...[
                  if (i > 0) const SizedBox(height: rowGap),
                  KMiniMediaRow(
                    title: _rows[i].title,
                    artist: _rows[i].artist,
                    time: _rows[i].time,
                    number: i + 1,
                    current: i == 1,
                    style: style,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
