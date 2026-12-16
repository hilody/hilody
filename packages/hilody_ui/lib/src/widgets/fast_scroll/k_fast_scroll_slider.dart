import 'package:material_ui/material_ui.dart';

/// The slider every fast-scroll bar or thumb speaks as: [label] from the
/// caller, value = the group at the top, increase / decrease = next /
/// previous group. Value and both neighbours are given together (Flutter
/// asserts it); at an end the neighbour is the group itself. Without groups
/// ([labelAt] gives null) it is a plain labelled slider with no actions.
class KFastScrollSlider extends StatelessWidget {
  const KFastScrollSlider({
    super.key,
    required this.label,
    required this.labelAt,
    required this.onStep,
    required this.onReveal,
    required this.child,
  });

  final String label;

  /// Label of the group at the top (0), after it (1) or before it (-1).
  final String? Function(int delta) labelAt;
  final ValueChanged<int> onStep;

  /// Assistive focus reached the slider.
  final VoidCallback onReveal;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final value = labelAt(0);
    return Semantics(
      container: true,
      slider: true,
      label: label,
      value: value,
      increasedValue: value == null ? null : labelAt(1) ?? value,
      decreasedValue: value == null ? null : labelAt(-1) ?? value,
      onIncrease: value == null ? null : () => onStep(1),
      onDecrease: value == null ? null : () => onStep(-1),
      onDidGainAccessibilityFocus: onReveal,
      child: child,
    );
  }
}

/// The slider of the desktop bar: an invisible strip over its track that
/// takes no touch (the bar does) and exists while the list scrolls.
class KFastScrollTrackSlider extends StatelessWidget {
  const KFastScrollTrackSlider({
    super.key,
    required this.repaint,
    required this.scrollable,
    required this.label,
    required this.labelAt,
    required this.onStep,
  });

  final Listenable repaint;
  final bool Function() scrollable;
  final String label;
  final String? Function(int delta) labelAt;
  final ValueChanged<int> onStep;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: repaint,
    builder: (context, _) => scrollable()
        ? KFastScrollSlider(
            label: label,
            labelAt: labelAt,
            onStep: onStep,
            onReveal: () {},
            child: const IgnorePointer(child: SizedBox.expand()),
          )
        : const SizedBox.shrink(),
  );
}
