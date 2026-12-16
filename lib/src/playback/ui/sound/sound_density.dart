import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Sizes of the sound sections, decided by the container that holds them (the
/// sheet or the desktop panel), never by the window width. The sections read
/// everything that differs between the two from here.
class SoundDensity {
  const SoundDensity({
    required this.dense,
    required this.gutter,
    required this.controlGutter,
    required this.systemRowHeight,
    required this.rowMinHeight,
    required this.valueWidth,
    required this.headingTop,
    required this.headingBottom,
    required this.speedHeadingTop,
    required this.controlsTop,
    required this.chipsTop,
    required this.dividerTop,
    required this.controlIconSize,
    required this.controlPadding,
    required this.speedFieldHeight,
    required this.speedFieldInnerWidth,
    required this.speedFieldMinWidth,
    required this.speedFieldRadius,
    required this.titlePadding,
  });

  /// The bottom sheet: text sits 24 dp from the edge.
  static const SoundDensity sheet = SoundDensity(
    dense: false,
    gutter: 24,
    controlGutter: 12,
    systemRowHeight: 40,
    rowMinHeight: 56,
    valueWidth: 48,
    headingTop: 16,
    headingBottom: 4,
    speedHeadingTop: KSpace.x1,
    controlsTop: 4,
    chipsTop: KSpace.x3,
    dividerTop: 12,
    controlIconSize: KIconSize.md,
    controlPadding: KSpace.x3,
    speedFieldHeight: KSpace.x9,
    speedFieldInnerWidth: 48,
    speedFieldMinWidth: 64,
    speedFieldRadius: 8,
    titlePadding: EdgeInsets.fromLTRB(24, 4, 24, 4),
  );

  /// The desktop panel: dropdown sizes (40 dp rows, 20 dp icons, small text),
  /// text sits 16 dp from the edge.
  static const SoundDensity panel = SoundDensity(
    dense: true,
    gutter: 16,
    controlGutter: 8,
    systemRowHeight: 40,
    rowMinHeight: KLayout.dropdownRowHeight,
    valueWidth: 40,
    headingTop: 12,
    headingBottom: 2,
    speedHeadingTop: 6,
    controlsTop: 2,
    chipsTop: 8,
    dividerTop: 8,
    controlIconSize: KIconSize.sm,
    controlPadding: KSpace.x2,
    speedFieldHeight: 24,
    speedFieldInnerWidth: 36,
    speedFieldMinWidth: 56,
    speedFieldRadius: 6,
    titlePadding: EdgeInsets.fromLTRB(16, 16, 16, 0),
  );

  /// Dropdown look: the rows and chips of `hilody_ui` take their dense form,
  /// the sliders their 24 dp box, and the text steps down one size.
  final bool dense;

  /// Side padding of headings, rows and chips.
  final double gutter;

  /// Side padding of a row that starts with an icon button (the button's own
  /// padding brings its glyph to [gutter]).
  final double controlGutter;

  /// Height of the "system volume" line.
  final double systemRowHeight;

  /// Least height of an output or ReplayGain row.
  final double rowMinHeight;

  /// Width of the percent text at 100 % text size; it grows with the scale.
  final double valueWidth;

  /// Space above and below a section heading.
  final double headingTop;
  final double headingBottom;

  /// Space above the speed heading, whose field is taller than its text.
  final double speedHeadingTop;

  /// Space between a heading and the slider row under it.
  final double controlsTop;

  /// Space above the quick-pick chips.
  final double chipsTop;

  /// Space above the line before the ReplayGain row.
  final double dividerTop;

  /// Glyph size and padding of the mute and − / + buttons.
  final double controlIconSize;
  final double controlPadding;

  /// Speed field: touch height, text width at 100 % text, least width, radius.
  final double speedFieldHeight;
  final double speedFieldInnerWidth;
  final double speedFieldMinWidth;
  final double speedFieldRadius;

  /// Space around the title of the whole sheet or panel.
  final EdgeInsets titlePadding;

  /// Width of the percent text under the current text scale.
  double valueWidthIn(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(valueWidth);

  /// Width of a − / + button: its glyph plus the padding on both sides.
  double get controlBox => controlIconSize + 2 * controlPadding;

  /// Distance from the row's edge to an end of the slider (gutter, button and
  /// the gap after it): the end labels line up under the slider ends.
  double get sliderInset => controlGutter + controlBox + KSpace.x1;

  /// Slider thumb and box size.
  KSliderDensity get sliderDensity =>
      dense ? KSliderDensity.dense : KSliderDensity.regular;

  /// The title of the whole sheet or panel.
  TextStyle? titleStyle(ThemeData theme) =>
      (dense ? theme.textTheme.titleSmall : theme.textTheme.titleLarge)
          ?.copyWith(fontWeight: FontWeight.w700);

  /// Title of a section: `primary` titleSmall in the sheet, a quiet bold
  /// labelMedium in the panel.
  TextStyle? headingStyle(ThemeData theme) => dense
      ? theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w700,
        )
      : theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w700,
        );

  /// The percent next to the volume slider.
  TextStyle? valueStyle(ThemeData theme) =>
      (dense ? theme.textTheme.bodySmall : theme.textTheme.bodyMedium)
          ?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontFeatures: const [FontFeature.tabularFigures()],
          );

  /// The number in the speed field.
  TextStyle? speedFieldStyle(ThemeData theme) =>
      (dense ? theme.textTheme.labelMedium : theme.textTheme.titleSmall)
          ?.copyWith(
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: theme.colorScheme.onSurface,
          );
}

/// Hands the container's [SoundDensity] to the sections below it.
class SoundDensityScope extends InheritedWidget {
  const SoundDensityScope({
    super.key,
    required this.density,
    required super.child,
  });

  final SoundDensity density;

  static SoundDensity of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<SoundDensityScope>();
    assert(scope != null, 'sound sections need a SoundDensityScope');
    return scope?.density ?? SoundDensity.sheet;
  }

  @override
  bool updateShouldNotify(SoundDensityScope old) => density != old.density;
}
