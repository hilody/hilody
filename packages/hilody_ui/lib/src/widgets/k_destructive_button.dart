import 'package:material_ui/material_ui.dart';

import 'k_busy_label.dart';

/// Filled `error` button: the confirm action of an [AlertDialog] that asks
/// before a destructive step (`confirmAction(destructive: true)`, the history
/// clear dialog).
///
/// A footer / control button inside a modal sheet or screen whose other
/// buttons are `KModalButton`s uses `KModalButton(emphasis:
/// KModalEmphasis.destructive)` instead. Never both in one footer.
/// [onPressed] null = disabled. While [busy] it is locked, stays red at the
/// same size and shows a spinner.
class KDestructiveButton extends StatelessWidget {
  const KDestructiveButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.busy = false,
    this.busyLabel,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final bool busy;

  /// What a screen reader says while [busy]; null keeps the child's own text.
  final String? busyLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: scheme.error,
        foregroundColor: scheme.onError,
        disabledBackgroundColor: busy ? scheme.error : null,
        disabledForegroundColor: busy ? scheme.onError : null,
      ),
      onPressed: busy ? null : onPressed,
      child: KBusyLabel(busy: busy, label: busyLabel, child: child),
    );
  }
}
