import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../tokens/k_motion.dart';
import '../tokens/k_shape.dart';
import '../tokens/k_space.dart';
import 'k_row_edges.dart';
import 'k_sheet_grip.dart';

/// 45 % black: the barrier of the desktop dialogs that tint the window and the
/// scrim painted by the overlay page frames.
// reuse-ok: kui-scrim-45: kScrim45 itself
const Color kScrim45 = Color(0x73000000);

/// The one centred dialog card of hilody_ui: [Dialog] with the large squircle,
/// rows inset ([KRowEdges.inset]) and a size box.
///
/// [maxHeight] null leaves the height to the content; [minHeight] makes the
/// card at least that tall. [barrierColor] null keeps the theme barrier.
/// [useRootNavigator] defaults to true: a dialog covers the whole window.
/// Internal to hilody_ui (not exported).
Future<T?> kShowDialogCard<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  required double maxWidth,
  double? maxHeight,
  double minHeight = 0,
  Color? barrierColor,
  bool useRootNavigator = true,
}) {
  // reuse-ok: kui-raw-dialog: modal surface owner: the one raw dialog and sheet call
  return showDialog<T>(
    context: context,
    animationStyle: KMotion.routeAnimationStyle(context),
    useRootNavigator: useRootNavigator,
    barrierColor: barrierColor,
    builder: (context) => KRowEdgesScope(
      edges: KRowEdges.inset,
      child: Dialog(
        shape: KShape.of(KRadius.xl, continuous: true),
        clipBehavior: Clip.antiAlias,
        // Loose maxWidth unlike showKDialog's tight width: sheet and picker
        // bodies stretch to fill the card width themselves.
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: maxWidth,
            maxHeight: maxHeight ?? double.infinity,
            minHeight: minHeight,
          ),
          child: builder(context),
        ),
      ),
    ),
  );
}

/// The one bottom sheet of hilody_ui: scroll controlled, safe area, grip
/// ([KSheetGrip], counted inside [maxHeight]), top large squircle, rows full
/// bleed ([KRowEdges.fullBleed]).
///
/// The content may use at most [maxHeight], less while the keyboard is up
/// (the box shrinks with the keyboard; with no text field it changes nothing),
/// and exactly that much when [fixedHeight]. [bottomGap] sits under the
/// content, above the keyboard and the system bottom inset (the keyboard
/// covers that inset, so the two never add up). [keyboardAware] false leaves the sheet as it
/// is while the keyboard is up (no shrinking); it pads the bottom by the
/// largest system bottom inset plus [bottomGap]. [scrimAlpha] null keeps the theme scrim.
/// Internal to hilody_ui (not exported).
Future<T?> kShowBottomSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  required double maxHeight,
  bool fixedHeight = false,
  bool draggable = true,
  double? scrimAlpha,
  double bottomGap = KSpace.x2,
  bool useRootNavigator = true,
  bool keyboardAware = true,
}) {
  final windowHeight = MediaQuery.sizeOf(context).height;
  // reuse-ok: kui-raw-dialog: modal surface owner: the one raw dialog and sheet call
  return showModalBottomSheet<T>(
    context: context,
    sheetAnimationStyle: KMotion.routeAnimationStyle(context),
    useRootNavigator: useRootNavigator,
    isScrollControlled: true,
    useSafeArea: true,
    enableDrag: draggable,
    barrierColor: scrimAlpha == null
        ? null
        : Theme.of(context).colorScheme.scrim.withValues(alpha: scrimAlpha),
    shape: KShape.of(
      BorderRadius.vertical(top: KRadius.xl.topLeft),
      continuous: true,
    ),
    constraints: BoxConstraints(maxHeight: maxHeight),
    builder: (context) {
      // The keyboard shrinks the room the content may use.
      if (!keyboardAware) {
        // The route's safe area leaves the bottom alone: the last row must
        // clear the system navigation area. Gesture navigation reports it
        // differently per phone (padding, view padding or gesture insets,
        // and MIUI full-screen gestures report none at all), so take the
        // largest and keep [bottomGap] as the floor.
        final media = MediaQuery.of(context);
        final system = math.max(
          media.padding.bottom,
          math.max(media.viewPadding.bottom, media.systemGestureInsets.bottom),
        );
        return KRowEdgesScope(
          edges: KRowEdges.fullBleed,
          child: Padding(
            padding: EdgeInsets.only(bottom: system + bottomGap),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                KSheetGrip(dismissible: draggable),
                Flexible(child: _withoutBottomInset(context, builder)),
              ],
            ),
          ),
        );
      }
      final keyboard = MediaQuery.viewInsetsOf(context).bottom;
      // The route's safe area leaves the bottom alone, so the content clears
      // the system navigation area here. Zero while the keyboard covers it.
      final system = MediaQuery.paddingOf(context).bottom;
      final available = math.min(maxHeight, windowHeight - keyboard - system);
      return KRowEdgesScope(
        edges: KRowEdges.fullBleed,
        child: Padding(
          padding: EdgeInsets.only(bottom: keyboard + system + bottomGap),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: available,
              minHeight: fixedHeight ? available : 0,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                KSheetGrip(dismissible: draggable),
                Flexible(
                  fit: fixedHeight ? FlexFit.tight : FlexFit.loose,
                  child: _withoutBottomInset(context, builder),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// The sheet has cleared the system bottom inset itself, so its content must
/// not see it again (a toast host or a list would add it a second time).
Widget _withoutBottomInset(BuildContext context, WidgetBuilder builder) =>
    MediaQuery.removePadding(
      context: context,
      removeBottom: true,
      child: Builder(builder: builder),
    );

/// Gives [node] focus once [result] completes, after the route's own focus
/// handling has run, and only while [node] is still attached to the tree.
/// A null [node] returns [result] as it is.
Future<T?> kReturnFocusAfter<T>(Future<T?> result, FocusNode? node) {
  if (node == null) return result;
  return result.whenComplete(() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (node.context?.mounted == true) node.requestFocus();
    });
  });
}
