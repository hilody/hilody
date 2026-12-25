import 'package:material_ui/material_ui.dart';

import '../tokens/k_icon_size.dart';
import 'k_spinner.dart';

/// A button's label; while [busy] a spinner stands in its place and the button
/// keeps its size. The ring takes the button's text colour, so the locked
/// button must set `disabledForegroundColor`.
class KBusyLabel extends StatelessWidget {
  const KBusyLabel({
    super.key,
    required this.busy,
    required this.child,
    this.label,
  });

  final bool busy;
  final Widget child;

  /// What a screen reader says while [busy]; null keeps the child's own text.
  final String? label;

  @override
  Widget build(BuildContext context) {
    if (!busy) return child;
    return Semantics(
      label: label,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Visibility(
            visible: false,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            maintainSemantics: label == null,
            child: child,
          ),
          KSpinner(
            size: KIconSize.xs,
            color: DefaultTextStyle.of(context).style.color,
          ),
        ],
      ),
    );
  }
}
