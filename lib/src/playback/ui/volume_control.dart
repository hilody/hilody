import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../state/volume_controls.dart';
import 'volume_icon.dart';

/// Desktop volume: mute button and an 84 dp slider. It follows
/// [volumeViewProvider] and changes the level through [volumeControlsProvider].
/// The scroll wheel over the control steps the volume by one notch.
class VolumeControl extends ConsumerWidget {
  const VolumeControl({super.key});

  static const double sliderWidth = 84;

  /// Scrolling up raises the volume. Muted, it continues from the level
  /// before the mute (the facade knows it).
  void _onScroll(WidgetRef ref, PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
    ref
        .read(volumeControlsProvider.notifier)
        .stepBy(event.scrollDelta.dy < 0 ? 1 : -1);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final view = ref.watch(volumeViewProvider);
    final controls = ref.read(volumeControlsProvider.notifier);
    return Listener(
      onPointerSignal: (e) => _onScroll(ref, e),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          KIconButton(
            icon: volumeIconFor(view),
            tooltip: !view.known
                ? l10n.playbackVolume
                : view.muted
                ? l10n.playbackUnmute
                : l10n.playbackMute,
            onPressed: view.enabled ? controls.toggleMute : null,
          ),
          SizedBox(
            width: VolumeControl.sliderWidth,
            child: KSlider(
              value: view.value,
              min: view.min,
              max: view.max,
              divisions: view.divisions,
              density: KSliderDensity.compact,
              // The outer listener owns the wheel (it also covers the mute
              // button and unmutes from the level before the mute).
              wheel: false,
              // A click here must not take the arrow keys from the player.
              focusOnClick: false,
              stepFrom: view.stepFrom,
              keyStep: view.step,
              semanticLabel: l10n.playbackVolume,
              valueToText: (v) => '${view.percentOf(v)}%',
              onChanged: view.enabled ? (v) => controls.set(v.round()) : null,
            ),
          ),
        ],
      ),
    );
  }
}
