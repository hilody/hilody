import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../tokens/k_modal.dart';
import '../tokens/k_motion.dart';
import 'anchored_panel_layout.dart';
import 'k_busy_modal_scope.dart';
import 'k_modal_esc_scope.dart';
import 'k_modal_surface.dart';
import 'k_row_edges.dart';

/// Opens [child] as the desktop panel anchored to [anchor] (a global rect, see
/// [AnchoredPanelLayout.rectOf]): tonal surface, large squircle corners,
/// elevation 3, placed under the anchor (flipped above when there is no
/// room, or with [stayBelow] always under it, shortened to the room there so
/// the content scrolls), no barrier tint. A tap outside and Esc close it, and
/// [returnFocus] gets focus after it closes. [child] sets its own width.
/// [insetRows] gives rows inside the rounded, inset tint of a panel; false
/// leaves them as the caller built them. While [busy] is true, Back, Esc and
/// barrier taps are blocked.
///
/// The one place that builds this panel: pickers, dropdowns and popovers call
/// it, a screen never builds its own.
Future<T?> showKAnchoredPanel<T>(
  BuildContext context, {
  required Rect anchor,
  required WidgetBuilder builder,
  KAnchorAlign align = KAnchorAlign.start,
  bool insetRows = true,
  bool stayBelow = false,
  FocusNode? returnFocus,
  ValueListenable<bool>? busy,
}) {
  final side = AnchoredPanelSide();
  // reuse-ok: kui-raw-dialog: modal surface owner: anchored panel route
  final result = showDialog<T>(
    context: context,
    animationStyle: KMotion.routeAnimationStyle(context),
    // The panel is placed in global coordinates; the route's safe area would
    // shift it by the insets.
    useSafeArea: false,
    barrierColor: KModalScrim.of(
      Theme.of(context).colorScheme,
      KModalScrim.none,
    ),
    builder: (context) {
      final panel = CustomSingleChildLayout(
        delegate: AnchoredPanelLayout(
          anchor,
          align: align,
          bottomInset: MediaQuery.paddingOf(context).bottom,
          stayBelow: stayBelow,
          side: side,
        ),
        child: kAnchoredPanelMaterial(context, builder(context)),
      );
      Widget scoped = KModalEscScope(
        child: insetRows
            ? KRowEdgesScope(edges: KRowEdges.inset, child: panel)
            : panel,
      );
      if (busy != null) {
        scoped = KBusyModalScope(busy: busy, child: scoped);
      }
      return scoped;
    },
  );
  return kReturnFocusAfter<T>(result, returnFocus);
}

/// The anchored panel surface: tonal, large squircle, elevation 3. Shared by
/// [showKAnchoredPanel] and the sort popover, which place it differently.
Widget kAnchoredPanelMaterial(BuildContext context, Widget child) => Material(
  elevation: 3,
  color: KModal.panelSurface(Theme.of(context).colorScheme),
  shape: KModal.panelShape,
  clipBehavior: Clip.antiAlias,
  child: child,
);

/// Global rect of the widget behind [key], or null when it is not on screen:
/// the anchor of [showKAnchoredPanel].
Rect? kAnchorRectOf(GlobalKey? key) => AnchoredPanelLayout.rectOf(key);
