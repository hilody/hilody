import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'k_icon_button.dart';

/// A filled button with [label]; with no room for the whole word it becomes a
/// round filled icon button, so the row it sits in never wraps.
class KFitLabelButton extends StatelessWidget {
  const KFitLabelButton({
    super.key,
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String label;

  /// Shown on the worded button only when it says more than [label].
  final String tooltip;
  final VoidCallback? onPressed;

  static const double _trailing = 6;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelLarge;
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final text = TextPainter(
          text: TextSpan(text: label, style: style),
          textScaler: scaler,
          textDirection: Directionality.of(context),
        )..layout();
        // Padding, glyph and gap around the word: 14 + 18 + 8 + 16.
        final needed = text.width + 56;
        text.dispose();
        if (needed > constraints.maxWidth) {
          return KIconButton.yieldSpace(
            child: IconButton.filled(
              tooltip: tooltip,
              onPressed: onPressed,
              icon: Icon(icon),
            ),
          );
        }
        // Up to 6 dp more after the word, only out of room left over: with
        // the row's 2 dp gap that is 8 to the next button.
        final spare = math.min(_trailing, constraints.maxWidth - needed);
        final button = FilledButton.icon(
          onPressed: onPressed,
          // Tighter than M3's 16 / 24: a 360 dp phone leaves 180 dp beside
          // the cover, and the word should still fit there.
          style: FilledButton.styleFrom(
            padding: const EdgeInsetsDirectional.only(start: 14, end: 16),
          ),
          icon: Icon(icon),
          label: Text(label, maxLines: 1, softWrap: false),
        );
        return Padding(
          padding: EdgeInsetsDirectional.only(end: spare),
          child: tooltip == label
              ? button
              : Tooltip(message: tooltip, child: button),
        );
      },
    );
  }
}
