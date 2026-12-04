import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/seek_bar_style.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';
import '../../../../playback/ui/seek_bar_look.dart' show seekColoursOf;
import 'seek_bar_preview_clock.dart';
import 'seek_bar_preview_draw.dart';
import 'seek_bar_previews.dart';
import 'seek_bar_style_labels.dart' show seekBarStyleTitle;
import '../../../../foundation/format/duration_clock.dart';

/// A seek bar of [style] at the stored options of its group, moved by
/// [clock], with the elapsed and total time under it. Touch, drag, drag up to
/// cancel and the keys seek the pretend clock; nothing reaches the player.
/// While a finger holds the bar the elapsed time follows it and the clock
/// waits. Used by the preview block and by the customise sheet.
class SeekDemoBar extends ConsumerStatefulWidget {
  const SeekDemoBar({
    super.key,
    required this.clock,
    required this.style,
    this.levels,
  });

  final SeekPreviewClock clock;
  final SeekBarStyle style;

  /// Waveform of the playing track; null draws the sample.
  final Uint8List? levels;

  @override
  ConsumerState<SeekDemoBar> createState() => _SeekDemoBarState();
}

class _SeekDemoBarState extends ConsumerState<SeekDemoBar> {
  Duration? _scrub;

  void _onScrub(Duration? at) {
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
    final text = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final style = widget.style;
    final tuning = ref.watch(seekStyleTuningProvider);
    final wave = waveOptionsOf(tuning, style);
    final squiggle = squiggleOptionsOf(tuning, style);
    final flat = flatOptionsOf(tuning, style);
    final paint = ref.watch(seekPaintProvider);
    final colors = seekColoursOf(paint, Theme.of(context).colorScheme);
    return ListenableBuilder(
      listenable: widget.clock,
      builder: (context, _) {
        final clock = widget.clock;
        final shown = _scrub ?? clock.position;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: seekBandHeight,
              child: buildSeekStyleBar(
                style: widget.style,
                position: clock.position,
                duration: clock.duration,
                onSeek: clock.seekTo,
                wave: wave,
                squiggle: squiggle,
                flat: flat,
                paint: paint,
                colors: colors,
                playing: clock.playing,
                levels: widget.levels,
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
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: KSpace.x2),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(formatClock(shown), style: text),
                  Text(formatClock(clock.duration), style: text),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The "Xem trước" block of the seek bar page: the bar on the pretend clock
/// (the chosen style, or the ★ style while the playing track has no waveform),
/// a small play / pause button and the one line that says how to try seeking;
/// a footer "Đang dùng: X" with the tonal "Tuỳ chỉnh" button, then a notice per
/// state under the card.
class SeekPreviewCard extends ConsumerWidget {
  const SeekPreviewCard({
    super.key,
    required this.clock,
    required this.onCustomise,
  });

  final SeekPreviewClock clock;

  /// Opens the sheet of the style in use.
  final VoidCallback onCustomise;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final chosen = ref.watch(seekBarStyleProvider);
    final draw = ref.watch(seekPreviewDrawProvider);
    final name = seekBarStyleTitle(l10n, chosen);
    final notices = [
      if (MediaQuery.disableAnimationsOf(context))
        l10n.settingsSeekBarNoticeReduceMotion,
      if (draw.fallbackShown)
        l10n.settingsSeekBarNoticeNoWave(
          seekBarStyleTitle(l10n, draw.style),
          name,
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: scheme.surfaceContainerLow,
          shape: KShape.of(KRadius.lg),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              KSpace.x3,
              KSpace.x3,
              KSpace.x3,
              KSpace.x2,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SeekDemoBar(
                  clock: clock,
                  style: draw.style,
                  levels: draw.levels,
                ),
                const KGap(6),
                _playRow(context, l10n, scheme),
                const KGap(KSpace.x2),
                _footer(context, l10n, scheme, name),
              ],
            ),
          ),
        ),
        for (final message in notices) ...[
          const KGap(KSpace.x2),
          KInlineNotice(icon: KIcons.info, message: message),
        ],
      ],
    );
  }

  Widget _playRow(
    BuildContext context,
    AppLocalizations l10n,
    ColorScheme scheme,
  ) => Row(
    children: [
      ValueListenableBuilder<bool>(
        valueListenable: clock.playingListenable,
        // The filled disc of the Now Playing button, 40 dp.
        builder: (context, playing, _) => KIconButton.yieldSpace(
          child: IconButton.filled(
            icon: Icon(playing ? KIcons.pause : KIcons.play),
            style: IconButton.styleFrom(fixedSize: const Size.square(40)),
            tooltip: playing ? l10n.playbackPause : l10n.playbackPlay,
            onPressed: clock.togglePlaying,
          ),
        ),
      ),
      const KGap(KSpace.x3),
      Expanded(
        child: Text(
          l10n.settingsSeekBarPreviewHint,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ),
    ],
  );

  /// "Đang dùng: **X**" and the tonal button; the style name is not repeated
  /// in the button's label.
  Widget _footer(
    BuildContext context,
    AppLocalizations l10n,
    ColorScheme scheme,
    String name,
  ) {
    final text = Theme.of(context).textTheme.bodyMedium;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.only(top: KSpace.x2),
        child: Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: '${l10n.settingsSeekBarInUse} '),
                    TextSpan(
                      text: name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                style: text,
              ),
            ),
            const KGap(KSpace.x2),
            KModalButton(
              label: l10n.settingsSeekBarTune,
              semanticLabel: l10n.settingsSeekBarTuneFor(name),
              emphasis: KModalEmphasis.tonal,
              icon: KIcons.customise,
              onPressed: onCustomise,
            ),
          ],
        ),
      ),
    );
  }
}
