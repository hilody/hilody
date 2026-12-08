import 'package:material_ui/material_ui.dart';

/// Number pill on a cover (track number, chart rank): round for one digit,
/// wider for more. Text scale is clamped so the pill stays inside a small
/// cover. [top] is a top rank: `primary` fill, `onPrimary` text; otherwise a
/// 55 % `scrim` fill with white text. The number is read once, as text of the
/// merged row it sits in.
class KCoverNumberBadge extends StatelessWidget {
  const KCoverNumberBadge({super.key, required this.number, this.top = false});

  final int number;
  final bool top;

  /// Alpha of the `scrim` fill of a plain (not top-rank) badge.
  static const double scrimAlpha = 0.55;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    final style = theme.textTheme.labelSmall!.copyWith(
      color: top ? theme.colorScheme.onPrimary : Colors.white,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final height = scaler.scale(style.fontSize ?? 11) * (style.height ?? 1.3);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: top
            ? theme.colorScheme.primary
            : theme.colorScheme.scrim.withValues(alpha: scrimAlpha),
        borderRadius: BorderRadius.circular(height),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: height, minHeight: height),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: number > 9 ? 3 : 0),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Text(
              '$number',
              maxLines: 1,
              softWrap: false,
              textScaler: scaler,
              style: style,
            ),
          ),
        ),
      ),
    );
  }
}
