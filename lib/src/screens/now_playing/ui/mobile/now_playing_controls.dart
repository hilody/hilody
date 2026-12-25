import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../playback/ui/flight_source.dart';
import '../../../../playback/ui/play_pause_button.dart';
import '../../../../playback/ui/transport_buttons.dart';

/// Height of the controls row on the page: the filled play disc.
const double nowPlayingControlsHeight = 72;

/// Play disc of the lyrics footer.
const double lyricsFooterPlaySize = 56;

/// `Shuffle · [Previous · Play/Pause · Next] · Repeat` under the time row. The
/// three buttons are centred in the row; Shuffle and Repeat each sit in the
/// middle of the space between the row's edge and the outer glyph.
///
/// The page has the 72 dp disc and larger glyphs, and its Play and Next carry
/// the pieces that fly to the queue sheet ([flight]); the [compact] footer of
/// the lyrics screen has a 56 dp disc, smaller glyphs and no flight. Repeat
/// opens its menu above the row.
class NowPlayingControls extends StatelessWidget {
  const NowPlayingControls({
    super.key,
    this.flight,
    this.compact = false,
    this.onSkip,
    this.discSize = nowPlayingControlsHeight,
  });

  /// The pieces that fly to the queue sheet; null for none.
  final FlightSource? flight;

  /// The play disc where not [compact].
  final double discSize;

  /// The smaller footer layout.
  final bool compact;
  final VoidCallback? onSkip;

  Widget _fly(FlightPiece piece, Widget child) => flight == null
      ? child
      : FlightPieceHost(source: flight!, piece: piece, child: child);

  @override
  Widget build(BuildContext context) {
    final side = compact ? KIconSize.sm : KIconSize.md;
    final outer = compact ? KIconSize.md : KIconSize.lg;
    return KTransportRow(
      start: ShuffleButton(iconSize: side),
      cluster: [
        PreviousButton(iconSize: outer, prominent: true, onSkip: onSkip),
        _fly(
          FlightPiece.play,
          PlayPauseButton(
            filled: true,
            iconSize: compact ? KIconSize.lg : KIconSize.xl,
            // The filled disc is a size of its own, not an icon size.
            size: compact ? lyricsFooterPlaySize : discSize,
          ),
        ),
        _fly(
          FlightPiece.next,
          NextButton(iconSize: outer, prominent: true, onSkip: onSkip),
        ),
      ],
      end: RepeatButton(iconSize: side, menuAbove: true),
    );
  }
}
