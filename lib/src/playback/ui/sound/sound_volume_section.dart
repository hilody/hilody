import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../platform/state/system_audio_provider.dart';
import '../../state/playback_settings_providers.dart';
import '../../state/system_audio_state_provider.dart';
import '../../state/volume_controls.dart';
import '../volume_icon.dart';
import 'sound_density.dart';
import 'sound_heading.dart';

/// Volume: mute button, slider (a drag on it only moves the level) and the
/// percent. On Android with the app's own volume on, a line under it shows the
/// system level and opens the phone's volume panel. A fixed-volume output
/// dims the slider and the button.
class SoundVolumeSection extends ConsumerWidget {
  const SoundVolumeSection({super.key, this.autofocusSlider = false});

  /// The slider takes focus, its ring shown, when the section appears: a
  /// panel opened with the keyboard.
  final bool autofocusSlider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final density = SoundDensityScope.of(context);
    final view = ref.watch(volumeViewProvider);
    final controls = ref.read(volumeControlsProvider.notifier);
    final own =
        ref.watch(systemAudioProvider).available &&
        ref.watch(ownVolumeSettingProvider);
    final level = view.muted ? 0 : view.percent;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SoundHeading(title: l10n.playbackVolume),
        Padding(
          padding: EdgeInsets.fromLTRB(
            density.controlGutter,
            density.controlsTop,
            density.gutter,
            0,
          ),
          child: Row(
            children: [
              KIconButton(
                icon: volumeIconFor(view),
                tooltip: view.muted ? l10n.playbackUnmute : l10n.playbackMute,
                size: density.controlIconSize,
                padding: EdgeInsets.all(density.controlPadding),
                onPressed: view.enabled ? controls.toggleMute : null,
              ),
              const SizedBox(width: KSpace.x1),
              Expanded(
                child: KSlider(
                  value: view.value,
                  min: view.min,
                  max: view.max,
                  divisions: view.divisions,
                  drag: KSliderDrag.exclusive,
                  density: density.sliderDensity,
                  autofocus: autofocusSlider,
                  autofocusViaKeyboard: true,
                  stepFrom: view.stepFrom,
                  keyStep: view.step,
                  semanticLabel: own
                      ? l10n.playbackVolumeOwn
                      : l10n.playbackVolume,
                  valueToText: (v) => l10n.settingsPercent(view.percentOf(v)),
                  onChanged: view.enabled
                      ? (v) => controls.set(v.round())
                      : null,
                ),
              ),
              const SizedBox(width: KSpace.x1),
              ExcludeSemantics(
                child: SizedBox(
                  width: density.valueWidthIn(context),
                  child: Text(
                    l10n.settingsPercent(level),
                    textAlign: TextAlign.end,
                    style: density.valueStyle(theme),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (own) const _SystemVolumeLine(),
      ],
    );
  }
}

/// "System volume 60 %" with an open icon: shows the phone's media level and
/// opens its volume panel. The text and icon are one group centred over the
/// whole sheet width; the tap area and the press tint span the full width.
class _SystemVolumeLine extends ConsumerWidget {
  const _SystemVolumeLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final density = SoundDensityScope.of(context);
    final state = ref.watch(systemAudioStateProvider).value;
    if (state == null) return const SizedBox.shrink();
    // The same view and formula as the slider's percent.
    final view = VolumeView.system(
      state: state,
      wanted: null,
      levelBeforeMute: null,
    );
    final percent = view.muted ? 0 : view.percent;
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Semantics(
      button: true,
      label: l10n.playbackSoundSystemVolumeSemantic(percent),
      excludeSemantics: true,
      onTap: ref.read(systemAudioProvider).showVolumePanel,
      child: Material(
        type: MaterialType.transparency,
        child: KFocusInkWell(
          borderRadius: BorderRadius.zero,
          onTap: ref.read(systemAudioProvider).showVolumePanel,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: density.systemRowHeight),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: density.gutter),
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        l10n.playbackSoundSystemVolume(percent),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: color,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(KIcons.openInNew, size: KIconSize.xs, color: color),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
