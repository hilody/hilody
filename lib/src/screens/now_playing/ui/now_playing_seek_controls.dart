import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/state/playback_providers.dart';
import 'now_playing_seek_slot.dart';

/// How far above the play disc a tap still plays / pauses instead of seeking:
/// the empty margin the band keeps under the wave zone, plus a little of the
/// zone's own lower edge.
const double nowPlayingPlayLift = (seekBandHeight - waveformMaxExtent) / 2 + 10;

/// The seek slot over a controls row (mobile page and lyrics footer). The
/// strip of the band just above the play disc also toggles playback, so a tap
/// that misses the disc by a little plays instead of jumping to a position.
/// The strip is translucent: the band still gets the pointer, so a drag or a
/// hold that starts there still scrubs.
class NowPlayingSeekControls extends ConsumerWidget {
  const NowPlayingSeekControls({
    super.key,
    required this.controls,
    required this.discSize,
  });

  /// The row with the play disc, directly under the band.
  final Widget controls;

  /// Width of the play disc, which the strip matches.
  final double discSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Stack(
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [const NowPlayingSeekSlot(), controls],
        ),
        Positioned(
          top: nowPlayingSeekSlotHeight - nowPlayingPlayLift,
          height: nowPlayingPlayLift,
          left: 0,
          right: 0,
          child: Center(
            child: ExcludeSemantics(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => ref.read(playerControllerProvider).playPause(),
                child: SizedBox(width: discSize, height: nowPlayingPlayLift),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
