import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/seek_bar_style.dart';
import '../../../../playback/domain/seek_style_draw.dart';
import '../../../../playback/domain/seek_style_resolver.dart';
import '../../../../playback/state/installed_seek_styles_provider.dart';
import '../../../../playback/state/installed_skin_seek_styles_provider.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';
import '../../../../playback/state/seek_skin_random_provider.dart';
import '../../../../playback/state/seek_style_draw_provider.dart';
import 'seek_bar_preview_clock.dart';
import 'seek_bar_draw_views.dart';
import 'seek_bar_preview_draw.dart';
import 'seek_bar_skin_retry.dart';
import 'seek_bar_style_labels.dart' show seekBarDrawnTitle;
import '../../../../foundation/format/duration_clock.dart';

/// A seek bar of [style] at the stored options of its group, moved by
/// [clock], with the elapsed and total time under it. Touch, drag, drag up to
/// cancel and the keys seek the pretend clock; nothing reaches the player.
/// While a finger holds the bar the elapsed time follows it and the clock
/// waits. Used by the preview block.
class SeekDemoBar extends ConsumerStatefulWidget {
  const SeekDemoBar({
    super.key,
    required this.clock,
    required SeekBarStyle this.style,
    this.levels,
    this.skinBleed = 0,
  }) : draw = null;

  /// A bar of an already resolved style (a plugin, or a built-in with its
  /// options): the Xem trước block uses it.
  const SeekDemoBar.draw({
    super.key,
    required this.clock,
    required SeekStyleDraw this.draw,
    this.levels,
    this.skinBleed = 0,
  }) : style = null;

  final SeekPreviewClock clock;
  final SeekBarStyle? style;
  final SeekStyleDraw? draw;

  /// Waveform of the playing track; null draws the sample.
  final Uint8List? levels;

  /// Horizontal room each side for a plugin skin layer (see
  /// [KSeekBand.skinBleed]).
  final double skinBleed;

  @override
  ConsumerState<SeekDemoBar> createState() => _SeekDemoBarState();
}

class _SeekDemoBarState extends ConsumerState<SeekDemoBar> {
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
    final text = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final draw =
        widget.draw ??
        seekStyleDrawOf(
          DrawnBuiltin(widget.style!),
          ref.watch(seekStyleTuningProvider),
        );
    final render = watchSeekRender(context, ref, draw);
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
              child: KSeekBleedFrame(
                bleed: widget.skinBleed,
                child: buildSeekDrawBar(
                  draw: draw,
                  render: render,
                  position: clock.position,
                  duration: clock.duration,
                  onSeek: clock.seekTo,
                  playing: clock.playing,
                  skinBleed: widget.skinBleed,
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

/// The "Xem trước" card of the seek bar page, a sliver: the bar on the pretend
/// clock (the chosen style, or the ★ style while the playing track has no
/// waveform), which stays on screen while the rest of the card scrolls under
/// it; then a small play / pause button with the line that says how to try
/// seeking, a notice per state, and [tune] (the Tuỳ chỉnh block).
class SeekPreviewCard extends ConsumerWidget {
  const SeekPreviewCard({
    super.key,
    required this.clock,
    this.useRandomSkins = false,
    this.tuning = false,
    this.tune,
  });

  final SeekPreviewClock clock;

  /// When true (`SeekBarSkinsPage`), follows [seekRandomResolvedStyleProvider]
  /// so random-per-song picks preview live.
  final bool useRandomSkins;

  /// Tuỳ chỉnh is open: the chosen style is drawn over the sample even while
  /// the playing track has no waveform, or its options would change nothing.
  final bool tuning;

  final Widget? tune;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final resolved = ref.watch(
      useRandomSkins
          ? seekRandomResolvedStyleProvider
          : resolvedSeekStyleProvider,
    );
    var draw = ref.watch(
      useRandomSkins ? seekSkinsPreviewDrawProvider : seekPreviewDrawProvider,
    );
    // Pending (a stored plugin while the plugins load): no name, no notice.
    final pending = resolved.mainPending || draw.draw == null;
    final sample = !pending && tuning && draw.fallbackShown;
    final star = sample ? seekBarDrawnTitle(l10n, draw.draw!.drawn) : '';
    if (sample) {
      draw = SeekPreviewDraw(
        draw: ref.watch(
          useRandomSkins ? seekRandomMainDrawProvider : seekMainDrawProvider,
        ),
      );
    }
    final unreadable = pending ? null : resolved.unreadableSkinMain;
    final raw = unreadable == null
        ? null
        : ref.watch(
            installedSkinSeekStylesProvider.select(
              (a) => a.value?.byId[unreadable.installId],
            ),
          );
    final retry =
        raw != null &&
            canRetrySkinDecode(raw, ref.watch(skinDecodeFailuresProvider))
        ? () => retrySkinDecode(context, raw)
        : null;
    final color = scheme.surfaceContainerLow;
    // Built here, not in the layout builder, so scrolling does not rebuild it.
    final bar = draw.draw == null
        ? const SizedBox(height: seekBandHeight, width: double.infinity)
        : SeekDemoBar.draw(
            clock: clock,
            draw: draw.draw!,
            levels: draw.levels,
            skinBleed: seekSkinBleedCard,
          );
    // The time bubble floats above the bar and the list cuts it at its top
    // edge, where the bar is held while the card scrolls.
    final headRoom = KSeekTimeBubble.reachOf(context);
    return DecoratedSliver(
      decoration: BoxDecoration(color: color, borderRadius: KRadius.lg),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverLayoutBuilder(
            builder: (context, constraints) {
              // Stuck at the top: square, with a line where the rest passes.
              final stuck = constraints.scrollOffset > 0;
              return PinnedHeaderSliver(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: stuck
                        ? null
                        : BorderRadius.vertical(top: KRadius.lg.topLeft),
                    border: stuck
                        ? Border(
                            bottom: BorderSide(color: scheme.outlineVariant),
                          )
                        : null,
                  ),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      KSpace.x3,
                      headRoom,
                      KSpace.x3,
                      0,
                    ),
                    child: bar,
                  ),
                ),
              );
            },
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: KSpace.x1),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: KSpace.x3),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const KGap(6),
                        _playRow(context, l10n, scheme),
                        if (unreadable != null)
                          _notice(
                            KIcons.errorCircle,
                            l10n.skinsSeekBarNoticeUnreadable(unreadable.name),
                            tone: KInlineNoticeTone.error,
                            emphasis: unreadable.name,
                            actionLabel: retry == null
                                ? null
                                : l10n.pluginsRetry,
                            onAction: retry,
                          ),
                        if (MediaQuery.disableAnimationsOf(context))
                          _notice(
                            KIcons.info,
                            l10n.settingsSeekBarNoticeReduceMotion,
                          ),
                        if (sample)
                          _notice(
                            KIcons.info,
                            l10n.settingsSeekBarNoticeSampleWave(star),
                          )
                        else if (!pending && draw.fallbackShown)
                          _notice(
                            KIcons.info,
                            l10n.settingsSeekBarNoticeNoWave(
                              seekBarDrawnTitle(l10n, draw.draw!.drawn),
                              seekBarDrawnTitle(l10n, resolved.shownMain),
                            ),
                          ),
                        const KGap(KSpace.x2),
                      ],
                    ),
                  ),
                  ?tune,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _notice(
    IconData icon,
    String message, {
    KInlineNoticeTone tone = KInlineNoticeTone.normal,
    String? emphasis,
    String? actionLabel,
    VoidCallback? onAction,
  }) => Padding(
    padding: const EdgeInsets.only(top: KSpace.x2),
    child: KInlineNotice(
      icon: icon,
      message: message,
      emphasis: emphasis,
      tone: tone,
      actionLabel: actionLabel,
      onAction: onAction,
    ),
  );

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
}
