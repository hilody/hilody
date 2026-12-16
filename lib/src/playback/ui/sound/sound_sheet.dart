import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'sound_body.dart';
import 'sound_density.dart';

/// Opens the sound sheet: a bottom sheet over the whole window, also on wide
/// mobile windows. It has no close button; it closes by drag, Back or a tap
/// on the scrim. [returnFocus] gets focus back when it closes.
Future<void> showSoundSheet(BuildContext context, {FocusNode? returnFocus}) =>
    showKSheet<void>(
      context,
      alwaysBottom: true,
      returnFocus: returnFocus,
      builder: (_) => const SoundSheet(),
    );

/// Content of the sound sheet: the shared [SoundBody] at sheet density.
class SoundSheet extends StatelessWidget {
  const SoundSheet({super.key});

  @override
  Widget build(BuildContext context) =>
      const SoundBody(density: SoundDensity.sheet);
}
