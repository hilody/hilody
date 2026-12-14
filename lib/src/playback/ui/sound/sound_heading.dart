import 'package:material_ui/material_ui.dart';

import 'sound_density.dart';

/// Title of a section of the sound sheet or panel; the look comes from the
/// [SoundDensity] (`primary` titleSmall like the section titles of Settings in
/// the sheet, a quiet bold labelMedium in the panel). [trailing] sits at the
/// end (the speed).
class SoundHeading extends StatelessWidget {
  const SoundHeading({
    super.key,
    required this.title,
    this.trailing,
    this.top,
    this.bottom,
  });

  final String title;
  final Widget? trailing;

  /// Space above; the speed heading takes less because its field is taller
  /// than its text. The density's own when null.
  final double? top;

  /// Space below; none for the speed heading, whose field is already tall.
  /// The density's own when null.
  final double? bottom;

  @override
  Widget build(BuildContext context) {
    final density = SoundDensityScope.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        density.gutter,
        top ?? density.headingTop,
        density.gutter,
        bottom ?? density.headingBottom,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: density.headingStyle(theme)),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ],
      ),
    );
  }
}
