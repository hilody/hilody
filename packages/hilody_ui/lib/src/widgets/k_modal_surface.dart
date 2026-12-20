import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../layout/form_factor.dart';
import '../tokens/k_layout.dart';
import '../tokens/k_modal.dart';
import '../tokens/k_motion.dart';
import '../tokens/k_space.dart';
import 'k_busy_modal_scope.dart';
import 'k_dialog_stack.dart';
import 'k_modal_esc_scope.dart';
import 'k_row_edges.dart';
import 'k_sheet_grip.dart';
import 'k_sheet_stack.dart';

/// Centred-dialog route that participates in Type B desktop dialog stacking via
/// [KDesktopDialogStackMixin]. Internal to hilody_ui.
class KStackedDialogRoute<T> extends RawDialogRoute<T>
    with KDesktopDialogStackMixin<T> {
  KStackedDialogRoute({
    required ColorScheme scheme,
    required bool initialDesktop,
    required this.isDialogReplacement,
    required bool reduceMotion,
    required CapturedThemes capturedThemes,
    required WidgetBuilder builder,
    required String barrierLabel,
    ValueListenable<bool>? busy,
  }) : _scheme = scheme,
       _desktopSurface = initialDesktop,
       super(
         barrierDismissible: true,
         barrierLabel: barrierLabel,
         barrierColor: KModalScrim.of(scheme, KModalScrim.dim),
         transitionDuration: reduceMotion ? Duration.zero : KMotion.dialogIn,
         transitionBuilder: (context, animation, _, child) {
           return reduceMotion ? child : kDialogTransition(animation, child);
         },
         pageBuilder: (context, _, _) {
           final route = ModalRoute.of(context)! as KStackedDialogRoute<T>;
           return Builder(
             builder: (context) {
               route._syncDesktop(FormFactor.of(context) == FormFactor.desktop);
               Widget body = KModalEscScope(child: Builder(builder: builder));
               if (busy != null) {
                 body = KBusyModalScope(busy: busy, child: body);
               }
               return KDesktopDialogRecedeHost(
                 route: route,
                 child: SafeArea(child: capturedThemes.wrap(body)),
               );
             },
           );
         },
       );

  final ColorScheme _scheme;
  bool _desktopSurface;
  KStackedSheetRoute<dynamic>? _prevMobileSheet;
  Animation<double>? _listenedMobileSheet;
  bool _lastLiveHasMobileSheetBelow = false;

  @override
  final bool isDialogReplacement;

  void _syncDesktop(bool value) {
    if (_desktopSurface == value) return;
    _desktopSurface = value;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      notifyDesktopDialogSurfaceChanged();
    });
  }

  bool get _isSelfDialogLeaving {
    final status = animation?.status;
    return status == AnimationStatus.reverse ||
        status == AnimationStatus.dismissed;
  }

  bool get _liveHasMobileSheetBelow {
    final sheet = _prevMobileSheet;
    if (sheet == null || !sheet.isActive) return false;
    final status = sheet.animation?.status;
    return status != AnimationStatus.reverse &&
        status != AnimationStatus.dismissed;
  }

  /// True on mobile when an active, non-popping bottom sheet sits directly
  /// below this dialog, so the dialog shares that sheet's single scrim instead
  /// of drawing a second dark barrier.
  bool get hasMobileSheetBelow {
    if (_desktopSurface) return false;
    if (_isSelfDialogLeaving) return _lastLiveHasMobileSheetBelow;
    _lastLiveHasMobileSheetBelow = _liveHasMobileSheetBelow;
    return _lastLiveHasMobileSheetBelow;
  }

  void _onMobileSheetStatus(AnimationStatus status) {
    notifyDesktopDialogSurfaceChanged();
  }

  void _syncMobileSheetListener() {
    final wanted = _prevMobileSheet?.animation;
    if (!identical(_listenedMobileSheet, wanted)) {
      _listenedMobileSheet?.removeStatusListener(_onMobileSheetStatus);
      _listenedMobileSheet = wanted;
      _listenedMobileSheet?.addStatusListener(_onMobileSheetStatus);
    }
  }

  @override
  bool get isDesktopDialogSurface => _desktopSurface;

  @override
  Color? get barrierColor =>
      (_desktopSurface && hasDesktopDialogBelow) ||
          (!_desktopSurface && hasMobileSheetBelow)
      ? KModalScrim.of(_scheme, KModalScrim.none)
      : KModalScrim.of(_scheme, KModalScrim.dim);

  @override
  void didChangePrevious(Route<dynamic>? previousRoute) {
    super.didChangePrevious(previousRoute);
    _prevMobileSheet = previousRoute is KStackedSheetRoute<dynamic>
        ? previousRoute
        : null;
    if (!_isSelfDialogLeaving) {
      _lastLiveHasMobileSheetBelow = _liveHasMobileSheetBelow;
    }
    _syncMobileSheetListener();
    handleDialogDidChangePrevious(previousRoute);
  }

  @override
  void didChangeNext(Route<dynamic>? nextRoute) {
    super.didChangeNext(nextRoute);
    handleDialogDidChangeNext(nextRoute);
  }

  @override
  void didPopNext(Route<dynamic> nextRoute) {
    super.didPopNext(nextRoute);
    handleDialogDidPopNext(nextRoute);
  }

  @override
  void dispose() {
    _listenedMobileSheet?.removeStatusListener(_onMobileSheetStatus);
    _listenedMobileSheet = null;
    _prevMobileSheet = null;
    handleDialogDispose();
    super.dispose();
  }

  @override
  Widget buildModalBarrier() => ListenableBuilder(
    listenable: dialogVisualChange,
    builder: (context, _) {
      final color = barrierColor;
      if (color != null && color.a != 0 && !offstage) {
        return AnimatedModalBarrier(
          color: animation!.drive(
            ColorTween(
              begin: color.withValues(alpha: 0),
              end: color,
            ).chain(CurveTween(curve: barrierCurve)),
          ),
          dismissible: barrierDismissible,
          semanticsLabel: barrierLabel,
          barrierSemanticsDismissible: semanticsDismissible,
        );
      }
      return ModalBarrier(
        color: color,
        dismissible: barrierDismissible,
        semanticsLabel: barrierLabel,
        barrierSemanticsDismissible: semanticsDismissible,
      );
    },
  );
}

/// Shared centred-dialog route of hilody_ui: dim scrim ([KModalScrim.dim], or
/// [KModalScrim.none] when stacked over an active desktop dialog), captured
/// inherited themes, safe area, [KModalEscScope], and fade + scale 96 -> 100 %
/// over [KMotion.dialogIn] (instant with no scale when reduced motion is
/// active). [returnFocus] gets focus after the route closes.
/// Internal to hilody_ui (not exported).
Future<T?> kShowDialogRoute<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool useRootNavigator = true,
  FocusNode? returnFocus,
  ValueListenable<bool>? busy,
  Route<dynamic>? replace,
  ValueChanged<ModalRoute<dynamic>>? onRoutePushed,
}) {
  final reduce = MediaQuery.disableAnimationsOf(context);
  final scheme = Theme.of(context).colorScheme;
  final desktop = FormFactor.of(context) == FormFactor.desktop;
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  if (replace != null &&
      (!replace.isActive ||
          !replace.isCurrent ||
          !identical(replace.navigator, navigator))) {
    return Future<T?>.value(null);
  }
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  final route = KStackedDialogRoute<T>(
    scheme: scheme,
    initialDesktop: desktop,
    isDialogReplacement: replace != null,
    reduceMotion: reduce,
    capturedThemes: themes,
    builder: builder,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    busy: busy,
  );
  final Future<T?> result = replace != null
      ? navigator.pushReplacement<T, Object?>(route)
      : navigator.push<T>(route);
  onRoutePushed?.call(route);
  return kReturnFocusAfter<T>(result, returnFocus);
}

Widget kDialogTransition(Animation<double> animation, Widget child) {
  final fade = CurveTween(curve: KMotion.dialogCurve);
  final grow = Tween<double>(
    begin: KMotion.dialogScaleBegin,
    end: 1,
  ).chain(fade);

  return FadeTransition(
    opacity: animation.drive(fade),
    child: ScaleTransition(scale: animation.drive(grow), child: child),
  );
}

/// The one centred dialog card of hilody_ui: [Dialog] with [KModal.dialogShape],
/// rows inset ([KRowEdges.inset]) and a size box.
///
/// [maxHeight] or [maxHeightFraction] (computed live from the current window
/// height, floored at 0) caps the card height; omitting both leaves the height
/// to the content. [minHeight] (or [fixedHeight] with [maxHeightFraction])
/// sets the height floor. Uses [KModalScrim.dim] via [kShowDialogRoute].
/// [useRootNavigator] defaults to true: a dialog covers the whole window.
/// Internal to hilody_ui (not exported).
Future<T?> kShowDialogCard<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  required double maxWidth,
  double? maxHeight,
  double? maxHeightFraction,
  double minHeight = 0,
  bool fixedHeight = false,
  bool useRootNavigator = true,
  FocusNode? returnFocus,
  ValueListenable<bool>? busy,
  Route<dynamic>? replace,
  ValueChanged<ModalRoute<dynamic>>? onRoutePushed,
}) {
  assert(
    maxHeight == null || maxHeightFraction == null,
    'pass either maxHeight or maxHeightFraction, not both',
  );
  return kShowDialogRoute<T>(
    context,
    useRootNavigator: useRootNavigator,
    returnFocus: returnFocus,
    busy: busy,
    replace: replace,
    onRoutePushed: onRoutePushed,
    builder: (context) {
      final height = maxHeightFraction == null
          ? maxHeight
          : math.max(
              0.0,
              MediaQuery.sizeOf(context).height * maxHeightFraction,
            );
      final effectiveMax = height ?? double.infinity;
      final effectiveMin = fixedHeight && height != null
          ? height
          : math.min(minHeight, effectiveMax);
      final recedeT = KDialogRecedeScope.progressOf(context);
      final contentOpacity = KDialogRecedeScope.contentOpacityOf(context);
      final baseSurface =
          DialogTheme.of(context).backgroundColor ??
          Theme.of(context).colorScheme.surfaceContainerHigh;
      final surface = recedeT <= 0
          ? null
          : Color.lerp(
              baseSurface,
              KModal.dialogRecedeSurface(Theme.of(context).colorScheme),
              recedeT,
            );
      return KRowEdgesScope(
        edges: KRowEdges.inset,
        child: Dialog(
          backgroundColor: surface,
          shape: KModal.dialogShape,
          clipBehavior: Clip.antiAlias,
          // Loose maxWidth unlike showKDialog's tight width: sheet and picker
          // bodies stretch to fill the card width themselves.
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: maxWidth,
              maxHeight: effectiveMax,
              minHeight: effectiveMin,
            ),
            child: Opacity(opacity: contentOpacity, child: builder(context)),
          ),
        ),
      );
    },
  );
}

/// The one bottom sheet of hilody_ui: scroll controlled, safe area, grip
/// ([KSheetGrip], counted inside the height cap), top large squircle, rows full
/// bleed ([KRowEdges.fullBleed]), light scrim ([KModalScrim.light]), capped
/// horizontally at [KLayout.sheet] and centred on wider screens.
///
/// The sheet may use at most [maxHeightFraction] of the live window height,
/// less while the keyboard is up (the box shrinks with the keyboard; with no
/// text field it changes nothing), and fills that height when [fixedHeight].
/// [bottomGap] sits under the content, above the keyboard and the system bottom
/// inset (the keyboard covers that inset, so the two never add up).
/// [keyboardAware] false leaves the sheet as it is while the keyboard is up (no
/// shrinking); it still caps height at [maxHeightFraction] and pads the bottom
/// by the largest system bottom inset plus [bottomGap].
/// Internal to hilody_ui (not exported).
Future<T?> kShowBottomSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  required double maxHeightFraction,
  bool fixedHeight = false,
  bool draggable = true,
  double bottomGap = KSpace.x2,
  bool useRootNavigator = true,
  bool keyboardAware = true,
  FocusNode? returnFocus,
  ValueListenable<bool>? busy,
  bool stacked = false,
  Route<dynamic>? replace,
  ValueChanged<ModalRoute<dynamic>>? onRoutePushed,
}) {
  final scheme = Theme.of(context).colorScheme;
  final localizations = MaterialLocalizations.of(context);
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  if (replace != null &&
      (!replace.isActive ||
          !replace.isCurrent ||
          !identical(replace.navigator, navigator))) {
    return Future<T?>.value(null);
  }
  final route = KStackedSheetRoute<T>(
    scheme: scheme,
    stacked: stacked,
    isReplacement: replace != null,
    capturedThemes: InheritedTheme.capture(
      from: context,
      to: navigator.context,
    ),
    barrierLabel: localizations.modalBarrierDismissLabel,
    barrierOnTapHint: localizations.scrimOnTapHint(
      localizations.bottomSheetLabel,
    ),
    sheetAnimationStyle: KMotion.routeAnimationStyle(context),
    isScrollControlled: true,
    useSafeArea: true,
    enableDrag: draggable,
    backgroundColor: KModal.sheetSurface(scheme),
    shape: KModal.sheetShape,
    constraints: const BoxConstraints(maxWidth: KLayout.sheet),
    builder: (context) {
      final scoped = KModalEscScope(
        child: kBuildBottomSheetContent(
          context,
          builder: builder,
          maxHeightFraction: maxHeightFraction,
          fixedHeight: fixedHeight,
          draggable: draggable,
          bottomGap: bottomGap,
          keyboardAware: keyboardAware,
        ),
      );
      if (busy == null) return scoped;
      return KBusyModalScope(busy: busy, blockDrag: true, child: scoped);
    },
  );
  final Future<T?> result = replace != null
      ? navigator.pushReplacement<T, Object?>(route)
      : navigator.push<T>(route);
  onRoutePushed?.call(route);
  return kReturnFocusAfter<T>(result, returnFocus);
}

Widget kBuildBottomSheetContent(
  BuildContext context, {
  required WidgetBuilder builder,
  required double maxHeightFraction,
  required bool fixedHeight,
  required bool draggable,
  required double bottomGap,
  required bool keyboardAware,
}) {
  final windowHeight = MediaQuery.sizeOf(context).height;
  final fractionCap = math.max(0.0, windowHeight * maxHeightFraction);
  final stackedCap = KStackedSheetScope.maxStackedHeightOf(context);
  final maxHeight = stackedCap == null
      ? fractionCap
      : math.min(fractionCap, stackedCap);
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
    final bottom = system + bottomGap;
    return KRowEdgesScope(
      edges: KRowEdges.fullBleed,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: EdgeInsets.only(bottom: bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              KSheetGrip(dismissible: draggable),
              Flexible(child: _withoutBottomInset(context, builder)),
            ],
          ),
        ),
      ),
    );
  }
  final keyboard = MediaQuery.viewInsetsOf(context).bottom;
  // The route's safe area leaves the bottom alone, so the content clears
  // the system navigation area here. Zero while the keyboard covers it.
  final system = MediaQuery.paddingOf(context).bottom;
  final paddingBottom = keyboard + system + bottomGap;
  final available = math.max(
    0.0,
    math.min(maxHeight, windowHeight) - paddingBottom,
  );
  return KRowEdgesScope(
    edges: KRowEdges.fullBleed,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Padding(
        padding: EdgeInsets.only(bottom: paddingBottom),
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
    ),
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
      if (node.context?.mounted == true && node.canRequestFocus) {
        node.requestFocus();
      }
    });
  });
}
