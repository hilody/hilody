import 'package:material_ui/material_ui.dart';

import '../layout/form_factor.dart';
import '../layout/k_button_metrics.dart';
import '../tokens/k_icon_size.dart';
import '../tokens/k_space.dart';

/// The button at an error or an empty state: "Thử lại" on a row, a band, an
/// error page or a form, and the one action of an empty page. Tonal
/// (`secondaryContainer`), the height and corners of a text chip
/// (`KButtonMetrics`), 16 dp side padding, an optional [icon].
///
/// [onPressed] null = locked (a countdown, or not allowed yet): the label
/// dims, the fill stays. [busy] puts a spinner over the label's place and
/// locks the button; the width does not change, so neighbours stay put.
/// [foreground] is the text colour of a tinted band (`errorFilled`): the fill
/// is then that colour at 12 % instead of `secondaryContainer`.
class KErrorAction extends StatelessWidget {
  const KErrorAction({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.busyLabel,
    this.foreground,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool busy;

  /// What a screen reader says while [busy]; defaults to [label].
  final String? busyLabel;
  final Color? foreground;

  /// Fill of a button on a tinted band, as a share of its text colour.
  static const double bandFill = 0.12;

  /// Share of the text colour a locked label keeps.
  static const double lockedLabel = 0.7;

  /// The fill and the label colour of the button on [scheme], for a band text
  /// colour [band] (null = no band). One place, so tests read the same pair.
  static (Color fill, Color label) colors(ColorScheme scheme, Color? band) {
    if (band == null) {
      return (scheme.secondaryContainer, scheme.onSecondaryContainer);
    }
    return (band.withValues(alpha: bandFill), band);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shell = FormFactor.of(context);
    final (fill, fg) = colors(scheme, foreground);
    final text = Visibility(
      visible: !busy,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: Text(label),
    );
    final child = busy
        ? Semantics(
            label: busyLabel ?? label,
            child: Stack(
              alignment: Alignment.center,
              children: [
                text,
                SizedBox.square(
                  dimension: KIconSize.xs,
                  child: CircularProgressIndicator(strokeWidth: 2, color: fg),
                ),
              ],
            ),
          )
        : text;
    final style = FilledButton.styleFrom(
      // Height and shape follow the shell here too, so the button is right
      // even outside the button scope.
      visualDensity: VisualDensity.standard,
      minimumSize: Size(0, KButtonMetrics.height(shell)),
      padding: const EdgeInsets.symmetric(horizontal: KSpace.x4),
      shape: RoundedRectangleBorder(borderRadius: KButtonMetrics.radius(shell)),
      backgroundColor: fill,
      foregroundColor: fg,
      disabledBackgroundColor: fill,
      disabledForegroundColor: busy ? fg : fg.withValues(alpha: lockedLabel),
    );
    final action = busy ? null : onPressed;
    return icon == null
        ? FilledButton.tonal(onPressed: action, style: style, child: child)
        : FilledButton.tonalIcon(
            onPressed: action,
            style: style,
            icon: Icon(icon),
            label: child,
          );
  }
}
