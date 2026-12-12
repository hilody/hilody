import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/playback_speed.dart';
import '../../state/playback_settings_providers.dart';
import '../../state/volume_controls.dart';
import '../volume_icon.dart';
import 'sound_format.dart';
import 'sound_sheet.dart';

/// The sound bar of the Now Playing page: speaker (mute / unmute), a volume
/// strip and the button that opens the sound sheet. 48 dp high, no ground of
/// its own.
///
/// The page gives it the full width of the screen's column plus
/// [overhang] on both sides: the buttons carry 12 dp of their 60 dp width
/// beyond the column of the tiles, and the glyphs sit on that column's edges.
/// The page keeps [gap] above and below it ([blockHeight] in all).
///
/// The strip moves the level only by a sideways drag, counted from where the
/// level stands (from the level before a mute while muted); a tap on it does
/// nothing and a vertical drag belongs to the page. It is never locked or
/// dimmed: on a fixed-volume output the strip and the speaker simply do
/// nothing, and the first frames before the level is read draw the bar at its
/// size with the strip left out.
///
/// Opens the sound sheet; the options button gets focus back when it closes.
/// At a speed other than 1x the button shows the speed in primary, or its icon
/// from 200 % text.
class NowPlayingSoundBar extends ConsumerStatefulWidget {
  const NowPlayingSoundBar({super.key});

  /// Height of the bar.
  static const double height = 48;

  /// Air the page keeps above and below the bar.
  static const double gap = KSpace.x2;

  /// How far the bar reaches outside the column of the tiles on each side.
  static const double overhang = KSpace.x3;

  /// Height the page reserves for the bar with its gaps.
  static const double blockHeight = gap + height + gap;

  /// Width of the two buttons.
  static const double buttonWidth = 60;

  @override
  ConsumerState<NowPlayingSoundBar> createState() => _NowPlayingSoundBarState();
}

class _NowPlayingSoundBarState extends ConsumerState<NowPlayingSoundBar> {
  /// Focus returns here after the sheet closes.
  final FocusNode _options = FocusNode(debugLabel: 'NowPlayingSoundBar');

  @override
  void dispose() {
    _options.dispose();
    super.dispose();
  }

  static const double _vertical =
      (NowPlayingSoundBar.height - KIconSize.md) / 2;

  /// Speaker: 60 x 48, the glyph at the start, on the column edge.
  static const EdgeInsetsDirectional _speakerPadding =
      EdgeInsetsDirectional.only(
        start: KSpace.x3,
        end: NowPlayingSoundBar.buttonWidth - KIconSize.md - KSpace.x3,
        top: _vertical,
        bottom: _vertical,
      );

  /// Options: 60 x 48 around a slot of [_optionsSlot]; the content sits at its
  /// end, so the glyph lines up with the column edge.
  static const double _optionsSlot =
      NowPlayingSoundBar.buttonWidth - 2 * KSpace.x3;
  static const EdgeInsets _optionsPadding = EdgeInsets.symmetric(
    horizontal: KSpace.x3,
    vertical: _vertical,
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final view = ref.watch(volumeViewProvider);
    final speed = ref.watch(speedProvider);
    final controls = ref.read(volumeControlsProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    final fast = (speed - PlaybackSpeed.normal).abs() > 0.001;
    final speedText = formatSpeed(context, speed);
    // Its own layer: a step of the volume repaints the bar, not the page.
    return RepaintBoundary(
      child: SizedBox(
        height: NowPlayingSoundBar.height,
        child: Row(
          children: [
            KIconButton(
              icon: volumeIconFor(view),
              tooltip: !view.known
                  ? l10n.playbackVolume
                  : view.muted
                  ? l10n.playbackUnmute
                  : l10n.playbackMute,
              padding: _speakerPadding,
              ringOnTarget: true,
              // Never null (no dimming); a fixed output ignores it in the facade.
              onPressed: controls.toggleMute,
            ),
            Expanded(child: _Strip(view: view)),
            KIconButton(
              focusNode: _options,
              tooltip: l10n.playbackSoundOpen,
              semanticLabel: fast
                  ? l10n.playbackSoundOpenSpeed(speedText)
                  : l10n.playbackSoundOpen,
              padding: _optionsPadding,
              ringOnTarget: true,
              color: fast ? scheme.primary : null,
              onPressed: () =>
                  unawaited(showSoundSheet(context, returnFocus: _options)),
              // A fixed slot, so the strip keeps its width with the text, the
              // speed icon or the options glyph in it.
              child: SizedBox(
                width: _optionsSlot,
                height: KIconSize.md,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child: !fast
                      ? const Icon(KIcons.customise)
                      : isLargeText(context)
                      ? const Icon(KIcons.speed)
                      : Text(
                          speedText,
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w500,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The volume strip. Before the level is known it keeps its size and draws
/// nothing (no thumb in a wrong place).
class _Strip extends ConsumerWidget {
  const _Strip({required this.view});

  final VolumeView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final controls = ref.read(volumeControlsProvider.notifier);
    final slider = KSlider(
      value: view.muted ? view.min : view.value,
      min: view.min,
      max: view.max,
      divisions: view.divisions,
      drag: KSliderDrag.relativeSideways,
      // The page scrolls with the wheel; a click must not take the arrow keys
      // from the player.
      wheel: false,
      focusOnClick: false,
      stepFrom: view.stepFrom,
      keyStep: view.step,
      semanticLabel: l10n.playbackVolume,
      valueToText: (v) => l10n.settingsPercent(view.percentOf(v)),
      // Never null: a locked slider would dim.
      onChanged: (v) => controls.set(v.round()),
    );
    // A fixed-volume output: the strip looks the same but takes no finger, no
    // focus and no reader action; the level is still read.
    if (view.known && !view.enabled) {
      return Semantics(
        label: l10n.playbackVolume,
        value: l10n.settingsPercent(view.muted ? 0 : view.percent),
        child: ExcludeSemantics(
          child: ExcludeFocus(child: IgnorePointer(child: slider)),
        ),
      );
    }
    if (view.known) return slider;
    return ExcludeSemantics(
      child: ExcludeFocus(
        child: IgnorePointer(child: Opacity(opacity: 0, child: slider)),
      ),
    );
  }
}
