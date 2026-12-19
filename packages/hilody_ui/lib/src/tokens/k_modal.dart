import 'package:material_ui/material_ui.dart';

import 'k_shape.dart';

/// Modal barrier scrim alphas over `ColorScheme.scrim`.
abstract final class KModalScrim {
  /// No visible tint: anchored panels and popovers.
  static const double none = 0;

  /// Soft dim: bottom sheets and side sheets.
  static const double light = 0.32;

  /// Medium dim: centred dialogs, desktop layered menus, overlay boxes.
  static const double dim = 0.45;

  /// Barrier colour for [alpha] over [scheme]'s `scrim` role.
  static Color of(ColorScheme scheme, double alpha) =>
      scheme.scrim.withValues(alpha: alpha);
}

/// Corner radii, shapes and surface fills of each modal host.
abstract final class KModal {
  /// Top corners of a bottom sheet.
  static BorderRadius get sheetRadius =>
      BorderRadius.vertical(top: KRadius.xl.topLeft);

  /// Continuous top-rounded shape of a bottom sheet.
  static ShapeBorder get sheetShape => KShape.of(sheetRadius, continuous: true);

  /// Fill of a bottom sheet.
  static Color sheetSurface(ColorScheme scheme) => scheme.surfaceContainerLow;

  /// Corners of a centred dialog card or overlay box.
  static const BorderRadius dialogRadius = KRadius.xl;

  /// Continuous rounded shape of a centred dialog card or overlay box.
  static ShapeBorder get dialogShape =>
      KShape.of(dialogRadius, continuous: true);

  /// Corners of an anchored panel or sort popover.
  static const BorderRadius panelRadius = KRadius.lg;

  /// Continuous rounded shape of an anchored panel or sort popover.
  static ShapeBorder get panelShape => KShape.of(panelRadius, continuous: true);

  /// Fill of an anchored panel or sort popover.
  static Color panelSurface(ColorScheme scheme) => scheme.surfaceContainerHigh;

  /// Leading corners of a side sheet.
  static const BorderRadius sideRadius = KRadius.md;

  /// Continuous start-rounded shape of a side sheet for [direction].
  static ShapeBorder sideShape(TextDirection direction) => KShape.of(
    BorderRadiusDirectional.horizontal(start: sideRadius.topLeft)
        .resolve(direction),
    continuous: true,
  );

  /// Fill of a side sheet.
  static Color sideSurface(ColorScheme scheme) => scheme.surfaceContainerLow;
}
