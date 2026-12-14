import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../state/volume_controls.dart';
import 'volume_icon.dart';

/// Desktop player bar: mute button and an 84 dp slider. It follows
/// [volumeViewProvider] and changes the level through [volumeControlsProvider].
/// The scroll wheel over the control steps the volume by one notch.
class VolumeControl extends ConsumerWidget {
  const VolumeControl({super.key});

  static const double sliderWidth = 84;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final view = ref.watch(volumeViewProvider);
    final controls = ref.read(volumeControlsProvider.notifier);
    return VolumeWheel(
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
          const DesktopVolumeSlider(),
        ],
      ),
    );
  }
}

/// The header and player bar share one wheel handler across button and track.
class VolumeWheel extends ConsumerWidget {
  const VolumeWheel({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Listener(
    onPointerSignal: (event) {
      if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
      ref
          .read(volumeControlsProvider.notifier)
          .stepBy(event.scrollDelta.dy < 0 ? 1 : -1);
    },
    child: child,
  );
}

/// The same compact track in the player bar and beside the sound button.
class DesktopVolumeSlider extends ConsumerWidget {
  const DesktopVolumeSlider({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(volumeViewProvider);
    final controls = ref.read(volumeControlsProvider.notifier);
    return SizedBox(
      width: VolumeControl.sliderWidth,
      child: KSlider(
        value: view.value,
        min: view.min,
        max: view.max,
        divisions: view.divisions,
        density: KSliderDensity.compact,
        wheel: false,
        // Clicking must leave the page's arrow keys alone.
        focusOnClick: false,
        stepFrom: view.stepFrom,
        keyStep: view.step,
        semanticLabel: AppLocalizations.of(context).playbackVolume,
        valueToText: (v) => '${view.percentOf(v)}%',
        onChanged: view.enabled ? (v) => controls.set(v.round()) : null,
      ),
    );
  }
}
