import 'package:hilody_ui/hilody_ui.dart' show KSeekBleedFrame, seekBandHeight;
import 'package:material_ui/material_ui.dart';

import '../../../playback/ui/playback_waveform_seek_bar.dart';

/// Height of the seek slot on Now Playing (mobile page, desktop track column,
/// lyrics screen footer): the waveform band of hilody_ui, one source. The
/// layouts reserve it, so no bar style, waveform state or song moves anything.
const double nowPlayingSeekSlotHeight = seekBandHeight;

/// The seek control of Now Playing (mobile page, desktop track column and the
/// lyrics screen footer): the waveform bar, centred in a fixed-height slot. It
/// repaints on its own, away from the rest of the page. The mini player and
/// the player bar keep the flat bar.
///
/// With [skinBleed] > 0 the plugin skin layer may extend [skinBleed] dp past
/// each horizontal edge of the slot. By default ([widen] true) this widget
/// widens its own [RepaintBoundary] above the bar via [KSeekBleedFrame] so its
/// layout width stays anchored to the host; pass [widen] false when an
/// ancestor (such as `NowPlayingSeekControls` around `KPanelFade`) already
/// widened the box above every narrow layer.
class NowPlayingSeekSlot extends StatelessWidget {
  const NowPlayingSeekSlot({super.key, this.skinBleed = 0, this.widen = true})
    : assert(skinBleed >= 0);

  final double skinBleed;
  final bool widen;

  @override
  Widget build(BuildContext context) {
    final content = RepaintBoundary(
      child: SizedBox(
        height: nowPlayingSeekSlotHeight,
        child: Center(child: PlaybackWaveformSeekBar(skinBleed: skinBleed)),
      ),
    );
    if (!widen || skinBleed <= 0) return content;
    return SizedBox(
      height: nowPlayingSeekSlotHeight,
      child: KSeekBleedFrame(bleed: skinBleed, child: content),
    );
  }
}
