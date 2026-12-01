import 'package:material_ui/material_ui.dart';

import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';

/// Keeps the visible surface of a [MenuAnchor] menu [KSpace.x4] away from the
/// left and right window edges.
///
/// `MenuAnchor` respects the ambient `MediaQuery` padding but clamps its panel
/// to the window with a zero margin and ignores `reservedPadding` for the
/// position. So the panel itself is made transparent and the visible surface
/// is drawn [inset] inside it sideways, and [shadowRoom] inside it vertically
/// (the panel clips its child, so the shadow needs that room). Use the parts
/// together: `MenuAnchor(reservedPadding: KMenuEdgeInset.reservedPadding,
/// style: KMenuEdgeInset.style(), alignmentOffset:
/// KMenuEdgeInset.alignmentOffset, menuChildren: [KMenuEdgeInset.surface(
/// color: …, child: rows)])`.
///
/// Trade-off: the transparent strips around the surface count as part of the
/// menu, so a tap on one does not dismiss it.
abstract final class KMenuEdgeInset {
  /// Margin between the visible surface and the window edge.
  static const double inset = KSpace.x4;

  /// Shifts the panel left so an unclamped menu shows its surface exactly
  /// where a plain menu would (mirrors in right-to-left).
  static const Offset alignmentOffset = Offset(-inset, -shadowRoom);

  /// Transparent room above and below the surface, for its shadow.
  static const double shadowRoom = KSpace.x2;

  /// The panel may use the whole window width: the [surface] insets already
  /// leave the margin, and the default 8 dp reserve would squeeze the panel.
  static const EdgeInsets reservedPadding = EdgeInsets.zero;

  /// Panel without a surface of its own: the [surface] draws it.
  static MenuStyle style() => const MenuStyle(
    backgroundColor: WidgetStatePropertyAll(Colors.transparent),
    surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
    shadowColor: WidgetStatePropertyAll(Colors.transparent),
    elevation: WidgetStatePropertyAll(0),
    padding: WidgetStatePropertyAll(EdgeInsets.zero),
  );

  /// The visible menu surface (default menu elevation and radius), inset from
  /// both sides of the panel.
  static Widget surface({required Color color, required Widget child}) =>
      Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: inset,
          vertical: shadowRoom,
        ),
        child: Material(
          color: color,
          elevation: 3,
          shape: const RoundedRectangleBorder(borderRadius: KRadius.xxs),
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
      );
}
