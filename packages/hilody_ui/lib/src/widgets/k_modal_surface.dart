import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../tokens/k_modal.dart';
import '../tokens/k_motion.dart';
import '../tokens/k_space.dart';
import 'k_row_edges.dart';
import 'k_sheet_grip.dart';

/// Shared centred-dialog route of hilody_ui: dim scrim ([KModalScrim.dim]),
/// captured inherited themes, safe area, and fade + scale 96 -> 100 % over
/// [KMotion.dialogIn] (instant with no scale when reduced motion is active).
/// Internal to hilody_ui (not exported).
Future<T?> kShowDialogRoute<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  Color? barrierColor,
  bool useRootNavigator = true,
}) {
  final reduce = MediaQuery.disableAnimationsOf(context);
  final scheme = Theme.of(context).colorScheme;
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  final fade = CurveTween(curve: KMotion.dialogCurve);
  final grow = Tween<double>(
    begin: KMotion.dialogScaleBegin,
    end: 1,
  ).chain(fade);
  // reuse-ok: kui-raw-dialog: modal surface owner: the one raw dialog and sheet call
  return showGeneralDialog<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: barrierColor ?? KModalScrim.of(scheme, KModalScrim.dim),
    transitionDuration: reduce ? Duration.zero : KMotion.dialogIn,
    transitionBuilder: (context, animation, _, child) {
      if (reduce) return child;
      return FadeTransition(
        opacity: animation.drive(fade),
        child: ScaleTransition(scale: animation.drive(grow), child: child),
      );
    },
    pageBuilder: (context, _, _) =>
        SafeArea(child: themes.wrap(Builder(builder: builder))),
  );
}

/// The one centred dialog card of hilody_ui: [Dialog] with [KModal.dialogShape],
/// rows inset ([KRowEdges.inset]) and a size box.
///
/// [maxHeight] null leaves the height to the content; [minHeight] makes the
/// card at least that tall. [barrierColor] defaults to [KModalScrim.dim].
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
  return kShowDialogRoute<T>(
    context,
    useRootNavigator: useRootNavigator,
    barrierColor: barrierColor,
    builder: (context) => KRowEdgesScope(
      edges: KRowEdges.inset,
      child: Dialog(
        shape: KModal.dialogShape,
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
/// bleed ([KRowEdges.fullBleed]), light scrim ([KModalScrim.light]).
///
/// The content may use at most [maxHeight], less while the keyboard is up
/// (the box shrinks with the keyboard; with no text field it changes nothing),
/// and exactly that much when [fixedHeight]. [bottomGap] sits under the
/// content, above the keyboard and the system bottom inset (the keyboard
/// covers that inset, so the two never add up). [keyboardAware] false leaves the sheet as it
/// is while the keyboard is up (no shrinking); it pads the bottom by the
/// largest system bottom inset plus [bottomGap].
/// Internal to hilody_ui (not exported).
Future<T?> kShowBottomSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  required double maxHeight,
  bool fixedHeight = false,
  bool draggable = true,
  double bottomGap = KSpace.x2,
  bool useRootNavigator = true,
  bool keyboardAware = true,
}) {
  final windowHeight = MediaQuery.sizeOf(context).height;
  final scheme = Theme.of(context).colorScheme;
  // reuse-ok: kui-raw-dialog: modal surface owner: the one raw dialog and sheet call
  return showModalBottomSheet<T>(
    context: context,
    sheetAnimationStyle: KMotion.routeAnimationStyle(context),
    useRootNavigator: useRootNavigator,
    isScrollControlled: true,
    useSafeArea: true,
    enableDrag: draggable,
    backgroundColor: KModal.sheetSurface(scheme),
    barrierColor: KModalScrim.of(scheme, KModalScrim.light),
    shape: KModal.sheetShape,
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
