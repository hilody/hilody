import 'package:material_ui/material_ui.dart';

import 'sound_density.dart';

/// Title of a section of the sound sheet: `titleSmall`, bold, `primary`, like
/// the section titles of Settings. [trailing] sits at the end (the speed).
class SoundHeading extends StatelessWidget {
  const SoundHeading({
    super.key,
    required this.title,
    this.trailing,
    this.top = 16,
    this.bottom = 4,
  });

  final String title;
  final Widget? trailing;

  /// Space above; the speed heading takes less because its field is 48 tall.
  final double top;

  /// Space below; none for the speed heading, whose field is already 48 tall.
  final double bottom;

  @override
  Widget build(BuildContext context) {
    final density = SoundDensityScope.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(density.gutter, top, density.gutter, bottom),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ],
      ),
    );
  }
}
