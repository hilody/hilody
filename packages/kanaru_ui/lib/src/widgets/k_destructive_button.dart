import 'package:material_ui/material_ui.dart';

/// Filled `error` button: the confirm action of an [AlertDialog] that asks
/// before a destructive step (`confirmAction(destructive: true)`, the history
/// clear dialog).
///
/// A footer / control button inside a modal sheet or screen whose other
/// buttons are `KModalButton`s uses `KModalButton(emphasis:
/// KModalEmphasis.destructive)` instead. Never both in one footer.
/// [onPressed] null = disabled.
class KDestructiveButton extends StatelessWidget {
  const KDestructiveButton({
    super.key,
    required this.onPressed,
    required this.child,
  });

  final VoidCallback? onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: scheme.error,
        foregroundColor: scheme.onError,
      ),
      onPressed: onPressed,
      child: child,
    );
  }
}
