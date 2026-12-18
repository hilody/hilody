import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/duration_clock.dart';
import '../../../playback/domain/seek_bar_style.dart';
import '../../../playback/domain/seek_style_draw.dart';
import '../../../playback/domain/seek_style_resolver.dart';
import '../../../playback/domain/seek_style_tuning.dart';
import '../../../playback/state/seek_bar_style_provider.dart';
import '../../../playback/state/seek_skin_providers.dart' as playback_skin;
import '../../../playback/ui/seek_style_render.dart';
import '../../settings/ui/appearance/seek_bar_draw_views.dart';
import '../../settings/ui/appearance/seek_bar_preview_clock.dart';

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

/// Diameter of the filled Play/Pause disc in Xem thử (no 56 dp token).
const double _playDiscSize = 56;

/// Sample Now Playing stage inside Xem thử: sample cover (shrinks when vertical
/// room is tight so the seek bar and buttons always keep their size), song
/// title/artist, the live seek bar drawn through the same 4a render path on a
/// pretend [SeekPreviewClock], elapsed/total times, and play/pause/prev/next
/// controls.
class SkinPreviewStage extends ConsumerStatefulWidget {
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
  ConsumerState<SkinPreviewStage> createState() => _SkinPreviewStageState();
}

class _SkinPreviewStageState extends ConsumerState<SkinPreviewStage> {
  Duration? _scrub;

  void _onScrub(Duration? at) {
    if (!mounted) return;
    widget.clock.hold(at != null);
    setState(() => _scrub = at);
  }

  @override
  void dispose() {
    widget.clock.hold(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final track =
        samplePreviewTracks[widget.trackIndex % samplePreviewTracks.length];

    final effectiveDraw =
        !widget.hasWaveform && waveSeekBarStyles.contains(widget.draw.base)
        ? seekStyleDrawOf(
            const DrawnBuiltin(SeekBarStyle.flat),
            SeekStyleTuning.empty,
          )
        : widget.draw;
    final render = renderSeekStyle(
      effectiveDraw,
      paint: ref.watch(seekPaintProvider),
      scheme: scheme,
      decoded: effectiveDraw.skin != null ? widget.decoded : null,
    );

    final timeStyle = text.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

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
                        maxSide: desktop || widget.fullscreen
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
                    ListenableBuilder(
                      listenable: widget.clock,
                      builder: (context, _) {
                        final clock = widget.clock;
                        final shown = _scrub ?? clock.position;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              height: seekBandHeight,
                              child: KSeekBleedFrame(
                                bleed: seekSkinBleedCard,
                                child: buildSeekDrawBar(
                                  draw: effectiveDraw,
                                  render: render,
                                  position: clock.position,
                                  duration: clock.duration,
                                  onSeek: clock.seekTo,
                                  playing: clock.playing,
                                  skinBleed: seekSkinBleedCard,
                                  semanticLabel: l10n.playbackSeek,
                                  semanticValue: l10n.playbackPositionValue(
                                    formatClock(shown),
                                    formatClock(clock.duration),
                                  ),
                                  bubbleLabel: formatClock,
                                  cancelLabel: l10n.playbackSeekCancel,
                                  onScrub: _onScrub,
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: KSpace.x1,
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(formatClock(shown), style: timeStyle),
                                  Text(
                                    formatClock(clock.duration),
                                    style: timeStyle,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    const KGap(KSpace.x2),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: KSpace.x4,
                      children: [
                        KIconButton(
                          icon: KIcons.skipPrevious,
                          tooltip: l10n.skinsPreviewPrevTrack,
                          onPressed: widget.onPrevTrack,
                        ),
                        ValueListenableBuilder<bool>(
                          valueListenable: widget.clock.playingListenable,
                          builder: (context, playing, _) =>
                              KIconButton.yieldSpace(
                                child: IconButton.filled(
                                  icon: Icon(
                                    playing ? KIcons.pause : KIcons.play,
                                  ),
                                  style: IconButton.styleFrom(
                                    fixedSize: const Size.square(_playDiscSize),
                                  ),
                                  tooltip: playing
                                      ? l10n.playbackPause
                                      : l10n.playbackPlay,
                                  onPressed: widget.clock.togglePlaying,
                                ),
                              ),
                        ),
                        KIconButton(
                          icon: KIcons.skipNext,
                          tooltip: l10n.skinsPreviewNextTrack,
                          onPressed: widget.onNextTrack,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          PositionedDirectional(
            top: KSpace.x2,
            end: KSpace.x2,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.surface.withValues(alpha: 0.7),
                shape: BoxShape.circle,
              ),
              child: KIconButton(
                icon: widget.fullscreen ? KIcons.collapse : KIcons.openFull,
                tooltip: widget.fullscreen
                    ? l10n.skinsPreviewExitFullscreen
                    : l10n.skinsPreviewFullscreen,
                onPressed: widget.onToggleFullscreen,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
