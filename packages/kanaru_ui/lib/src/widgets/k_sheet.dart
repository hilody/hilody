import 'package:material_ui/material_ui.dart';

import '../tokens/k_layout.dart';
import 'k_modal_surface.dart';
import 'k_sheet_modal.dart';

/// Look of [showKSheet].
enum KSheetDialog {
  /// The app's usual sheet and dialog.
  standard,

  /// A modal dialog (420 wide, 520 from 200 % text, scale-in, scrolls when
  /// taller than the window) from 600 dp up, and a soft bottom sheet (top
  /// radius 28, 92 % high, faint `primary` glow) below.
  modal,
}

/// Modal container: bottom sheet below [KBreakpoints.compactSheet], centred
/// dialog with the same content from there up.
///
/// The sheet has rounded top corners, a grip, a scrim, closes on Back
/// (including predictive back) and on dragging down. [fixedHeight] makes it
/// [maxHeightFraction] of the screen instead of fitting its content.
/// Rows inside follow the surface: [KRowEdges.fullBleed] in the sheet,
/// [KRowEdges.inset] in the dialog (see [KRowEdgesScope]).
/// [useRootNavigator] (default true) shows it above every nested navigator, so
/// a sheet covers the whole window (bottom bar, mini player, sidebar, player
/// bar). Pass false only to keep a modal on a tab, with a written reason.
///
/// [dialog] picks the look ([KSheetDialog.modal]: content scrolls, so it must
/// not hold an `Expanded`; [fixedHeight] then only applies to the sheet, and
/// [maxHeightFraction] is ignored: the modal look has its own sizes, 92 % high
/// for the sheet and the window minus margins for the dialog).
/// Esc closes the modal and is consumed by it. [returnFocus] gets focus after
/// the route closes, only while it is still attached to the tree.
/// [alwaysBottom] keeps the bottom sheet on wide windows too (the mobile shell
/// is up to 1200 dp wide) instead of switching to a dialog from 600 dp.
Future<T?> showKSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool draggable = true,
  double maxHeightFraction = 0.85,
  bool fixedHeight = false,
  bool useRootNavigator = true,
  KSheetDialog dialog = KSheetDialog.standard,
  bool alwaysBottom = false,
  FocusNode? returnFocus,
}) => showKSheetScrimmed<T>(
  context,
  builder: builder,
  draggable: draggable,
  maxHeightFraction: maxHeightFraction,
  fixedHeight: fixedHeight,
  useRootNavigator: useRootNavigator,
  dialog: dialog,
  alwaysBottom: alwaysBottom,
  returnFocus: returnFocus,
);

/// [showKSheet] with a scrim alpha for the plain bottom sheet. Internal to
/// kanaru_ui (hidden from the barrel): only [showKAdaptiveSheet] uses it.
Future<T?> showKSheetScrimmed<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool draggable = true,
  double maxHeightFraction = 0.85,
  bool fixedHeight = false,
  bool useRootNavigator = true,
  KSheetDialog dialog = KSheetDialog.standard,
  bool alwaysBottom = false,
  double? scrimAlpha,
  FocusNode? returnFocus,
}) {
  final result = _show<T>(
    context,
    builder: builder,
    draggable: draggable,
    maxHeightFraction: maxHeightFraction,
    fixedHeight: fixedHeight,
    useRootNavigator: useRootNavigator,
    dialog: dialog,
    alwaysBottom: alwaysBottom,
    scrimAlpha: scrimAlpha,
  );
  return kReturnFocusAfter<T>(result, returnFocus);
}

Future<T?> _show<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  required bool draggable,
  required double maxHeightFraction,
  required bool fixedHeight,
  required bool useRootNavigator,
  required KSheetDialog dialog,
  required bool alwaysBottom,
  double? scrimAlpha,
}) {
  final modal = dialog == KSheetDialog.modal;
  final size = MediaQuery.sizeOf(context);
  if (size.width >= KBreakpoints.compactSheet && !alwaysBottom) {
    if (modal) {
      return showKModalDialog<T>(
        context,
        builder: builder,
        useRootNavigator: useRootNavigator,
      );
    }
    return kShowDialogCard<T>(
      context,
      builder: builder,
      useRootNavigator: useRootNavigator,
      maxWidth: KLayout.sheet,
      maxHeight: size.height * maxHeightFraction,
      minHeight: fixedHeight ? size.height * maxHeightFraction : 0,
    );
  }
  if (modal) {
    return showKModalSheet<T>(
      context,
      builder: builder,
      draggable: draggable,
      fixedHeight: fixedHeight,
      useRootNavigator: useRootNavigator,
    );
  }
  return kShowBottomSheet<T>(
    context,
    builder: builder,
    useRootNavigator: useRootNavigator,
    maxHeight: size.height * maxHeightFraction,
    fixedHeight: fixedHeight,
    draggable: draggable,
    scrimAlpha: scrimAlpha,
  );
}
