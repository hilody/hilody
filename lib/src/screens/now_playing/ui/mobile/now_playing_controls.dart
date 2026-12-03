import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../playback/ui/play_pause_button.dart';
import '../../../../playback/ui/playback_time_label.dart';
import '../../../../playback/ui/transport_buttons.dart';
import '../../../../playback/ui/flight_source.dart';

/// Height of the controls row: the filled play disc.
const double nowPlayingControlsHeight = 72;

/// `elapsed · Previous · Play/Pause (72) · Next · total` in one row.
class NowPlayingControls extends StatelessWidget {
  const NowPlayingControls({super.key, required this.flight});

  final FlightSource flight;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const SizedBox(
          width: KSpace.x9,
          child: PlaybackTimeLabel(
            textAlign: TextAlign.start,
            followScrub: true,
          ),
        ),
        Expanded(
          // Scales down on a narrow screen instead of overflowing.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: KSpace.x3,
              children: [
                const PreviousButton(iconSize: KIconSize.lg),
                FlightPieceHost(
                  source: flight,
                  piece: FlightPiece.play,
                  child: const PlayPauseButton(
                    filled: true,
                    iconSize: KIconSize.xl,
                    // The 72 dp filled disc is a size of its own, not an icon size.
                    size: nowPlayingControlsHeight,
                  ),
                ),
                FlightPieceHost(
                  source: flight,
                  piece: FlightPiece.next,
                  child: const NextButton(iconSize: KIconSize.lg),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(
          width: KSpace.x9,
          child: PlaybackTimeLabel(total: true, textAlign: TextAlign.end),
        ),
      ],
    );
  }
}
