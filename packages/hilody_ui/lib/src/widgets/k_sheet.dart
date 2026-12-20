import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../layout/form_factor.dart';
import '../tokens/k_layout.dart';
import 'k_modal_surface.dart';
import 'k_sheet_stack.dart';

/// Whether [context] sits inside an open mobile bottom-sheet route
/// ([KStackedSheetRoute] on [FormFactor.mobile]). Callers opening another
/// sheet or menu from inside a sheet (such as the chat queue sheet) can use
/// this to stack over the parent sheet automatically.
bool kRouteIsSheet(BuildContext context) =>
    FormFactor.of(context) == FormFactor.mobile &&
    ModalRoute.of(context) is KStackedSheetRoute<dynamic>;

/// Modal container: bottom sheet on [FormFactor.mobile], centred dialog card on
/// [FormFactor.desktop].
///
/// The sheet has rounded top corners, a grip, a scrim, closes on Back
/// (including predictive back) and on dragging down. [fixedHeight] applies to
/// the bottom sheet only (making it fill [maxHeightFraction] of the live window
/// height instead of fitting its content). On desktop, [maxWidth] bounds the
/// dialog card (defaults to [KLayout.sheet]), and [desktopMaxHeight] caps its
/// height when given; otherwise [maxHeightFraction] (defaults to 0.85) acts as
/// the loose height cap.
/// Rows inside follow the surface: [KRowEdges.fullBleed] in the sheet,
/// [KRowEdges.inset] in the dialog (see [KRowEdgesScope]).
/// [useRootNavigator] (default true) shows it above every nested navigator, so
/// a sheet covers the whole window (bottom bar, mini player, sidebar, player
/// bar). Pass false only to keep a modal on a tab, with a written reason.
///
/// Esc closes the modal and is consumed by it. [returnFocus] gets focus after
/// the route closes, only while it is still attached to the tree. While [busy]
/// is true, Back, scrim taps, Esc and bottom-sheet drag are blocked.
///
/// When [stacked] is true on [FormFactor.mobile], this sheet opens as a stacked
/// child over an open parent sheet: its barrier is transparent (still
/// dismissible), its height leaves room for the parent's peek strip, and the
/// parent recedes behind it. When [replace] is given, this modal animates in
/// via `Navigator.pushReplacement` (instant under reduced motion) to replace
/// that exact route without un-receding the parent; if [replace] is no longer
/// active and current on the target navigator, this is a no-op returning
/// `Future.value(null)` (indistinguishable from a user dismissal).
Future<T?> showKSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool draggable = true,
  double maxHeightFraction = 0.85,
  double maxWidth = KLayout.sheet,
  double? desktopMaxHeight,
  bool fixedHeight = false,
  bool useRootNavigator = true,
  FocusNode? returnFocus,
  ValueListenable<bool>? busy,
  bool stacked = false,
  Route<dynamic>? replace,
  ValueChanged<ModalRoute<dynamic>>? onRoutePushed,
}) {
  if (FormFactor.of(context) == FormFactor.desktop) {
    return kShowDialogCard<T>(
      context,
      builder: builder,
      useRootNavigator: useRootNavigator,
      maxWidth: maxWidth,
      maxHeight: desktopMaxHeight,
      maxHeightFraction: desktopMaxHeight == null ? maxHeightFraction : null,
      returnFocus: returnFocus,
      busy: busy,
      replace: replace,
      onRoutePushed: onRoutePushed,
    );
  }
  return kShowBottomSheet<T>(
    context,
    builder: builder,
    useRootNavigator: useRootNavigator,
    maxHeightFraction: maxHeightFraction,
    fixedHeight: fixedHeight,
    draggable: draggable,
    returnFocus: returnFocus,
    busy: busy,
    stacked: stacked,
    replace: replace,
    onRoutePushed: onRoutePushed,
  );
}
