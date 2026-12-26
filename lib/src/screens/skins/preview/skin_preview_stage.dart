import 'package:flutter_riverpod/flutter_riverpod.dart' show AsyncValue;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/domain/seek_style_draw.dart';
import '../../../playback/state/seek_skin_providers.dart' as playback_skin;
import '../../settings/ui/appearance/seek_bar_preview_clock.dart';
import 'skin_preview_controls.dart';

/// Popular English sample tracks cycled in the sample Now Playing preview
/// (per UI sample-data rules: no audio, never touches the real player).
const List<({String title, String artist})> samplePreviewTracks = [
  (title: 'Shape of You', artist: 'Ed Sheeran'),
  (title: 'Blinding Lights', artist: 'The Weeknd'),
  (title: 'As It Was', artist: 'Harry Styles'),
];

/// Max width of the sample Now Playing column in Xem thử (no 460 token).
const double _stageColumnMaxWidth = 460;

/// Max sample cover side on desktop or fullscreen Xem thử (no cover token).
const double _coverMaxDesktop = 280;

/// Max sample cover side in the mobile split Xem thử (no cover token).
const double _coverMaxMobile = 220;

/// Sample Now Playing stage inside Xem thử: sample cover (shrinks when vertical
/// room is tight so the seek bar and buttons always keep their size), song
/// title/artist, the live seek bar drawn through the same 4a render path on a
/// pretend [SeekPreviewClock], elapsed/total times, and play/pause/prev/next
/// controls.
class SkinPreviewStage extends StatelessWidget {
  const SkinPreviewStage({
    super.key,
    required this.clock,
    required this.draw,
    required this.decoded,
    required this.trackIndex,
    required this.onPrevTrack,
    required this.onNextTrack,
    required this.hasWaveform,
    required this.fullscreen,
    required this.onToggleFullscreen,
  });

  final SeekPreviewClock clock;
  final SeekStyleDraw draw;
  final AsyncValue<playback_skin.DecodedSkin>? decoded;
  final int trackIndex;
  final VoidCallback onPrevTrack;
  final VoidCallback onNextTrack;
  final bool hasWaveform;
  final bool fullscreen;
  final VoidCallback onToggleFullscreen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final track = samplePreviewTracks[trackIndex % samplePreviewTracks.length];

    return ColoredBox(
      color: scheme.surface,
      child: Stack(
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _stageColumnMaxWidth),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: KSpace.x6,
                  vertical: KSpace.x4,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Flexible(
                      child: KShrinkingCover(
                        placeholderSeed: track.title,
                        maxSide: desktop || fullscreen
                            ? _coverMaxDesktop
                            : _coverMaxMobile,
                        radius: KRadius.lg,
                      ),
                    ),
                    const KGap(KSpace.x3),
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const KGap(KSpace.x2),
                    PreviewSeekBar(
                      clock: clock,
                      draw: draw,
                      decoded: decoded,
                      hasWaveform: hasWaveform,
                    ),
                    const KGap(KSpace.x2),
                    PreviewTransport(
                      clock: clock,
                      onPrevTrack: onPrevTrack,
                      onNextTrack: onNextTrack,
                    ),
                  ],
                ),
              ),
            ),
          ),
          PreviewFullscreenButton(
            fullscreen: fullscreen,
            onPressed: onToggleFullscreen,
          ),
        ],
      ),
    );
  }
}
