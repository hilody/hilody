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

/// Diameter of the filled Play/Pause disc in Xem thử (no 56 dp token).
const double _playDiscSize = 56;

/// The seek bar of Xem thử with its times, drawn through the same render path
/// as the player's on the pretend [clock].
class PreviewSeekBar extends ConsumerStatefulWidget {
  const PreviewSeekBar({
    super.key,
    required this.clock,
    required this.draw,
    required this.decoded,
    required this.hasWaveform,
  });

  final SeekPreviewClock clock;
  final SeekStyleDraw draw;
  final AsyncValue<playback_skin.DecodedSkin>? decoded;
  final bool hasWaveform;

  @override
  ConsumerState<PreviewSeekBar> createState() => _PreviewSeekBarState();
}

class _PreviewSeekBarState extends ConsumerState<PreviewSeekBar> {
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
    final timeStyle = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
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
    return ListenableBuilder(
      listenable: widget.clock,
      builder: (context, _) {
        final clock = widget.clock;
        final shown = _scrub ?? clock.position;
        return Column(
          mainAxisSize: MainAxisSize.min,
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
              padding: const EdgeInsets.symmetric(horizontal: KSpace.x1),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(formatClock(shown), style: timeStyle),
                  Text(formatClock(clock.duration), style: timeStyle),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Previous, play or pause on the pretend [clock], and next.
class PreviewTransport extends StatelessWidget {
  const PreviewTransport({
    super.key,
    required this.clock,
    required this.onPrevTrack,
    required this.onNextTrack,
  });

  final SeekPreviewClock clock;
  final VoidCallback onPrevTrack;
  final VoidCallback onNextTrack;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: KSpace.x4,
      children: [
        KIconButton(
          icon: KIcons.skipPrevious,
          tooltip: l10n.skinsPreviewPrevTrack,
          onPressed: onPrevTrack,
        ),
        ValueListenableBuilder<bool>(
          valueListenable: clock.playingListenable,
          builder: (context, playing, _) => KIconButton.yieldSpace(
            child: IconButton.filled(
              icon: Icon(playing ? KIcons.pause : KIcons.play),
              style: IconButton.styleFrom(
                fixedSize: const Size.square(_playDiscSize),
              ),
              tooltip: playing ? l10n.playbackPause : l10n.playbackPlay,
              onPressed: clock.togglePlaying,
            ),
          ),
        ),
        KIconButton(
          icon: KIcons.skipNext,
          tooltip: l10n.skinsPreviewNextTrack,
          onPressed: onNextTrack,
        ),
      ],
    );
  }
}

/// Over the top end corner of the stage.
class PreviewFullscreenButton extends StatelessWidget {
  const PreviewFullscreenButton({
    super.key,
    required this.fullscreen,
    required this.onPressed,
  });

  final bool fullscreen;
  final VoidCallback onPressed;

  /// Width of the corner it takes, its inset on both sides with it.
  static const double corner = KLayout.minTarget + 2 * KSpace.x2;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return PositionedDirectional(
      top: KSpace.x2,
      end: KSpace.x2,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.7),
          shape: BoxShape.circle,
        ),
        child: KIconButton(
          icon: fullscreen ? KIcons.collapse : KIcons.openFull,
          tooltip: fullscreen
              ? l10n.skinsPreviewExitFullscreen
              : l10n.skinsPreviewFullscreen,
          onPressed: onPressed,
        ),
      ),
    );
  }
}
