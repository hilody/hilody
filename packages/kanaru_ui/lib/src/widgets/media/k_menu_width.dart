import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../tokens/k_layout.dart';
import 'k_menu_edge_inset.dart';

/// Sizes a popup-menu body to the dropdown width rule: the width follows the
/// content between [KLayout.anchoredPickerMinWidth] and
/// [KLayout.anchoredPickerMaxWidth], and never exceeds the screen width less a
/// [KMenuEdgeInset.inset] margin on each side (the width of the visible
/// surface that `KMenuEdgeInset.surface` draws) (a small phone). Rows with an expanding title
/// need a bounded width; a menu measures its children by intrinsic width, so
/// this uses an intrinsic width, not a layout builder.
class KMenuWidth extends StatelessWidget {
  const KMenuWidth({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final room = math.max(
      0.0,
      MediaQuery.sizeOf(context).width - KMenuEdgeInset.inset * 2,
    );
    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: math.min(KLayout.anchoredPickerMinWidth, room),
        maxWidth: math.min(KLayout.anchoredPickerMaxWidth, room),
      ),
      child: IntrinsicWidth(child: child),
    );
  }
}
