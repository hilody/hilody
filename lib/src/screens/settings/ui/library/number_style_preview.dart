import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Picture on a card of the "Number style" picker: three real [KMediaCard]
/// rows in [style], scaled down to the card width. Being the real row, it can
/// never drift from the lists. Row 2 is the current one and shows the playing
/// bars at rest (no playback provider, no animation), whatever plays.
class NumberStylePreview extends StatelessWidget {
  const NumberStylePreview({super.key, required this.style});

  final KRowNumberStyle style;

  /// Width the rows are laid out at before they are scaled to the card.
  static const double _layoutWidth = 340;

  // Popular English songs (sample data rule); "Too Late" is the current row.
  static const _rows = <({String title, String artist, String time})>[
    (title: 'Alone Again', artist: 'The Weeknd', time: '4:10'),
    (title: 'Too Late', artist: 'The Weeknd', time: '3:59'),
    (title: 'Hardest to Love', artist: 'The Weeknd', time: '3:31'),
  ];

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return ExcludeSemantics(
      child: ExcludeFocus(
        child: IgnorePointer(
          // The rows sit inside the card's rounded box, not on its edges, so
          // the corners of the first and last row stay within its corners.
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.x1),
            child: MediaQuery(
              // A thumbnail keeps its text size; the card's name scales.
              data: media.copyWith(
                textScaler: TextScaler.noScaling,
                disableAnimations: true,
              ),
              child: KRowNumberStyleScope(
                style: style,
                child: FittedBox(
                  child: SizedBox(
                    width: _layoutWidth,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < _rows.length; i++) ...[
                          // Gaps only between rows, so the picture is centred.
                          if (i > 0) const SizedBox(height: KSpace.x1),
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
