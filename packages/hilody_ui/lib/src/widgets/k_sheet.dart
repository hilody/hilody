import 'package:material_ui/material_ui.dart';

import '../tokens/k_layout.dart';
import 'k_modal_esc_scope.dart';
import 'k_modal_surface.dart';

/// Modal container: bottom sheet below [KBreakpoints.compactSheet], centred
/// dialog with the same content from there up.
///
/// The sheet has rounded top corners, a grip, a scrim, closes on Back
/// (including predictive back) and on dragging down. [fixedHeight] makes it
/// [maxHeightFraction] of the screen instead of fitting its content.
/// [maxWidth] bounds the dialog card (defaults to [KLayout.sheet]).
/// Rows inside follow the surface: [KRowEdges.fullBleed] in the sheet,
/// [KRowEdges.inset] in the dialog (see [KRowEdgesScope]).
/// [useRootNavigator] (default true) shows it above every nested navigator, so
/// a sheet covers the whole window (bottom bar, mini player, sidebar, player
/// bar). Pass false only to keep a modal on a tab, with a written reason.
///
/// Esc closes the modal and is consumed by it. [returnFocus] gets focus after
/// the route closes, only while it is still attached to the tree.
/// [alwaysBottom] keeps the bottom sheet on wide windows too (the mobile shell
/// is up to 1200 dp wide) instead of switching to a dialog from 600 dp.
Future<T?> showKSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool draggable = true,
  double maxHeightFraction = 0.85,
  double maxWidth = KLayout.sheet,
  bool fixedHeight = false,
  bool useRootNavigator = true,
  bool alwaysBottom = false,
  FocusNode? returnFocus,
}) {
  final result = _show<T>(
    context,
    builder: (context) => KModalEscScope(child: Builder(builder: builder)),
    draggable: draggable,
    maxHeightFraction: maxHeightFraction,
    maxWidth: maxWidth,
    fixedHeight: fixedHeight,
    useRootNavigator: useRootNavigator,
    alwaysBottom: alwaysBottom,
  );
  return kReturnFocusAfter<T>(result, returnFocus);
}

Future<T?> _show<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  required bool draggable,
  required double maxHeightFraction,
  required double maxWidth,
  required bool fixedHeight,
  required bool useRootNavigator,
  required bool alwaysBottom,
}) {
  final size = MediaQuery.sizeOf(context);
  if (size.width >= KBreakpoints.compactSheet && !alwaysBottom) {
    return kShowDialogCard<T>(
      context,
      builder: builder,
      useRootNavigator: useRootNavigator,
      maxWidth: maxWidth,
      maxHeight: size.height * maxHeightFraction,
      minHeight: fixedHeight ? size.height * maxHeightFraction : 0,
    );
  }
  return kShowBottomSheet<T>(
    context,
    builder: builder,
    useRootNavigator: useRootNavigator,
    maxHeight: size.height * maxHeightFraction,
    fixedHeight: fixedHeight,
    draggable: draggable,
  );
}
