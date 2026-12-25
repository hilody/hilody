import 'package:material_ui/material_ui.dart';

import 'k_busy_label.dart';

/// The filled main button of a dialog or form footer. While [busy] it is
/// locked, keeps its size and fill, and shows a spinner; a screen reader says
/// [busyLabel] (or [label]). [onPressed] null = disabled.
class KMainButton extends StatelessWidget {
  const KMainButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.busyLabel,
    this.focusNode,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final String? busyLabel;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FilledButton(
      focusNode: focusNode,
      onPressed: busy ? null : onPressed,
      style: busy
          ? FilledButton.styleFrom(
              disabledBackgroundColor: scheme.primary,
              disabledForegroundColor: scheme.onPrimary,
            )
          : null,
      child: KBusyLabel(busy: busy, label: busyLabel, child: Text(label)),
    );
  }
}
