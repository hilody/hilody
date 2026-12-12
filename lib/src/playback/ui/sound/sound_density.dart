import 'package:material_ui/material_ui.dart';

/// Sizes of the sound sections, decided by the container that holds them (the
/// sheet today), never by the window width.
class SoundDensity {
  const SoundDensity({
    required this.gutter,
    required this.controlGutter,
    required this.systemRowHeight,
    required this.rowMinHeight,
    required this.valueWidth,
  });

  /// The bottom sheet: text sits 24 dp from the edge.
  static const SoundDensity sheet = SoundDensity(
    gutter: 24,
    controlGutter: 12,
    systemRowHeight: 40,
    rowMinHeight: 56,
    valueWidth: 48,
  );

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

  /// Width of the percent text under the current text scale.
  double valueWidthIn(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(valueWidth);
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
