import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'sound_density.dart';

/// One − or + button of the speed: a tap, Enter, Space or a screen reader is
/// one step, applied at once ([onStepOnce], the button's own press). A press
/// held for 400 ms goes on by itself (see [KHoldRepeat]): [onStep] for each
/// repeated step and [onEnd] once when it is over. At the bound the button is
/// dimmed and off.
class SoundSpeedStepButton extends StatelessWidget {
  const SoundSpeedStepButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onStep,
    required this.onEnd,
    required this.onStepOnce,
    this.focusNode,
  });

  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onStep;
  final VoidCallback onEnd;

  /// One step, applied at once.
  final VoidCallback onStepOnce;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final density = SoundDensityScope.of(context);
    return KHoldRepeat(
      enabled: enabled,
      onStep: onStep,
      onEnd: onEnd,
      child: KIconButton(
        icon: icon,
        tooltip: tooltip,
        focusNode: focusNode,
        size: density.controlIconSize,
        padding: EdgeInsets.all(density.controlPadding),
        onPressed: enabled ? onStepOnce : null,
      ),
    );
  }
}
