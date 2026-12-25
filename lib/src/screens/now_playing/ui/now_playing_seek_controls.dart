import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/state/playback_providers.dart';
import '../../../playback/ui/playback_time_row.dart';
import 'now_playing_seek_slot.dart';

/// Gap between the time row and the controls under it.
const double nowPlayingTimeControlsGap = KSpace.x2;

/// Height of the time row plus its gap to the controls at the current text
/// scale: what the block between the band and the controls takes.
double nowPlayingTimeBlockHeight(BuildContext context) =>
    KTimeRow.heightFor(context) + nowPlayingTimeControlsGap;

/// The seek slot over the time row and a controls row (mobile page and lyrics
/// footer). The strip between the band and the play disc (the time row and the
/// gap under it, as wide as the disc) also toggles playback, so a tap that
/// misses the disc by a little plays instead of doing nothing. The strip takes
/// none of the band: every tap on the band seeks.
///
/// With [onFormat] the strip is replaced by the format button.
///
/// The strip adds no semantics, so the two times and the format line stay
/// reachable for a screen reader.
class NowPlayingSeekControls extends ConsumerWidget {
  const NowPlayingSeekControls({
    super.key,
    required this.controls,
    required this.discSize,
    this.onFormat,
    this.panelProgress,
    this.skinBleed = 0,
    this.seekSlot = true,
    this.slotHeight = nowPlayingSeekSlotHeight,
  }) : assert(skinBleed >= 0),
       assert(seekSlot || onFormat != null, 'the strip stands under the band');

  /// False: no seek band, the time row first (the turntable, whose arm seeks).
  final bool seekSlot;

  /// Height the seek band takes in the layout. Lower than the band, the band
  /// keeps its size and reaches over what is above and below it.
  final double slotHeight;

  /// Key of the strip, for tests.
  @visibleForTesting
  static const stripKey = ValueKey('now-playing-play-strip');

  /// The row with the play disc, under the time row.
  final Widget controls;

  /// Width of the play disc, which the strip matches.
  final double discSize;

  /// Tap on the format line. Given: the format line is a button, its tap area
  /// is the row plus the gap under it, and there is no play strip (the strip
  /// would sit on the same place). Null: the strip, as on the lyrics screen.
  final VoidCallback? onFormat;

  /// Panel progress (0 = mini, 1 = Now Playing, 2 = queue) for staggered fades.
  final ValueListenable<double>? panelProgress;

  /// Horizontal room each side for the plugin skin layer to bleed outside the
  /// band; widens the frame above [KPanelFade] so no layer is narrower than
  /// the painted skin area.
  final double skinBleed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timeRow = onFormat == null
        ? const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PlaybackTimeRow(),
              SizedBox(height: nowPlayingTimeControlsGap),
            ],
          )
        : PlaybackTimeRow(onFormat: onFormat, tail: nowPlayingTimeControlsGap);
    Widget band = KSeekBleedFrame(
      bleed: skinBleed,
      child: KPanelFade(
        progress: panelProgress,
        fadeInStart: KPanelFeel.seekFadeInStart,
        child: NowPlayingSeekSlot(skinBleed: skinBleed, widen: false),
      ),
    );
    if (slotHeight < nowPlayingSeekSlotHeight) {
      band = OverflowBox(
        minHeight: nowPlayingSeekSlotHeight,
        maxHeight: nowPlayingSeekSlotHeight,
        child: band,
      );
    }
    return Stack(
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (seekSlot)
              SizedBox(width: double.infinity, height: slotHeight, child: band),
            KPanelFade(
              progress: panelProgress,
              fadeInStart: KPanelFeel.detailFadeInStart,
              fadeOutEnd: KPanelFeel.queueTimeFadeOutEnd,
              child: timeRow,
            ),
            controls,
          ],
        ),
        if (onFormat == null)
          Positioned(
            top: slotHeight,
            height: nowPlayingTimeBlockHeight(context),
            left: 0,
            right: 0,
            child: Center(
              child: ExcludeSemantics(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () => ref.read(playerControllerProvider).playPause(),
                  child: SizedBox(
                    key: stripKey,
                    width: discSize,
                    height: nowPlayingTimeBlockHeight(context),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
