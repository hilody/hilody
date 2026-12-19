import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../layout/form_factor.dart';
import '../tokens/k_layout.dart';
import 'k_modal_surface.dart';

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
Future<T?> showKSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool draggable = true,
  double maxHeightFraction = 0.85,
  double maxWidth = KLayout.sheet,
  double? desktopMaxHeight,
  EdgeInsets? desktopInsetPadding,
  bool fixedHeight = false,
  bool useRootNavigator = true,
  FocusNode? returnFocus,
  ValueListenable<bool>? busy,
}) {
  if (FormFactor.of(context) == FormFactor.desktop) {
    return kShowDialogCard<T>(
      context,
      builder: builder,
      useRootNavigator: useRootNavigator,
      maxWidth: maxWidth,
      maxHeight: desktopMaxHeight,
      maxHeightFraction: desktopMaxHeight == null ? maxHeightFraction : null,
      insetPadding: desktopInsetPadding,
      returnFocus: returnFocus,
      busy: busy,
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
  );
}
