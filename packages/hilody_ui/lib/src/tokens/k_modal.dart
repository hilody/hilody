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

  /// Near-opaque ground under cards that float on the app with no surface of
  /// their own; text on it is white in both themes.
  static const double deep = 0.88;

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

  /// Scale of a bottom sheet receded behind a stacked child sheet (anchored at
  /// top-center).
  static const double sheetRecedeScale = 0.9;

  /// Top strip of a receded parent sheet (its grip) left visible above the
  /// stacked child sheet.
  static const double sheetPeekHeight = 24;

  /// Minimum clearance kept between the status bar and a receded parent
  /// sheet's top edge.
  static const double sheetStatusBarGap = 6;

  /// Fill of a bottom sheet once it has receded behind a stacked child sheet.
  static Color sheetRecedeSurface(ColorScheme scheme) =>
      scheme.surfaceContainerHigh;

  /// Corners of a centred dialog card or overlay box.
  static const BorderRadius dialogRadius = KRadius.xl;

  /// Continuous rounded shape of a centred dialog card or overlay box.
  static ShapeBorder get dialogShape =>
      KShape.of(dialogRadius, continuous: true);

  /// Scale of a centred desktop dialog receded behind a stacked child dialog
  /// (anchored at its centre).
  static const double dialogRecedeScale = 0.95;

  /// Content opacity of a centred desktop dialog receded behind a stacked
  /// child dialog.
  static const double dialogRecedeOpacity = 0.55;

  /// Fill of a centred desktop dialog once it has receded behind a stacked
  /// child dialog.
  static Color dialogRecedeSurface(ColorScheme scheme) =>
      scheme.surfaceContainerHighest;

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
