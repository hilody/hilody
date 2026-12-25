import 'package:material_ui/material_ui.dart';

import '../tokens/k_layout.dart';
import 'k_busy_label.dart';
import 'k_error_action.dart';

/// One text (or prominent) action of a `KInlineNotice`, with the semantics of
/// a button whose label stays the action's own name. Used by the notice only;
/// not exported.
class KInlineNoticeAction extends StatelessWidget {
  const KInlineNoticeAction({
    super.key,
    required this.label,
    required this.onTap,
    required this.foreground,
    required this.filled,
    required this.primary,
    this.prominent = false,
    this.busy = false,
    this.busyLabel,
    this.semanticsLabel,
    this.enabled = true,
    this.error = false,
  });

  final String label;
  final VoidCallback? onTap;

  /// Text colour on a tinted strip.
  final Color foreground;

  /// The strip is tinted: the button takes [foreground].
  final bool filled;

  /// The first action; only it can be busy, prominent or have a longer
  /// screen-reader label.
  final bool primary;
  final bool prominent;
  final bool busy;
  final String? busyLabel;
  final String? semanticsLabel;

  /// False while the action is locked (a countdown); announced as disabled.
  final bool enabled;

  /// The notice is an error one: the first action is the tonal
  /// [KErrorAction] (on a tinted strip, [foreground] at 12 % as its fill).
  final bool error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isBusy = primary && busy;
    final isProminent = primary && prominent;
    final child = KBusyLabel(busy: isBusy, child: Text(label));
    final onPressed = isBusy ? null : onTap;
    final Widget button = primary && error
        ? KErrorAction(
            label: label,
            onPressed: onTap,
            busy: busy,
            foreground: filled ? foreground : null,
          )
        : isProminent
        ? FilledButton(
            onPressed: onPressed,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, KLayout.compactButton),
              disabledBackgroundColor: isBusy ? scheme.primary : null,
              disabledForegroundColor: isBusy ? scheme.onPrimary : null,
            ),
            child: child,
          )
        : TextButton(
            onPressed: onPressed,
            style: TextButton.styleFrom(
              foregroundColor: filled ? foreground : null,
              disabledForegroundColor: isBusy
                  ? (filled ? foreground : scheme.primary)
                  : null,
            ),
            child: child,
          );
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      onTap: onPressed,
      label: isBusy
          ? (busyLabel ?? label)
          : (primary ? (semanticsLabel ?? label) : label),
      excludeSemantics: true,
      child: button,
    );
  }
}
