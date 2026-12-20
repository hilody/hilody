import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../tokens/k_modal.dart';
import 'k_dialog_stack.dart';

/// A [ModalBottomSheetRoute] that participates in Mochy-style vertical sheet
/// stacking.
///
/// - When [stacked] is true, this route is a child sheet over another sheet:
///   its barrier is transparent ([KModalScrim.none]) yet still dismissible,
///   its maximum height leaves room for the status bar, [KModal.sheetStatusBarGap]
///   and the parent's [KModal.sheetPeekHeight] strip, and it reports its laid-out
///   height so the parent sheet underneath can rest [KModal.sheetPeekHeight]
///   above it.
/// - When a [stacked] child sits above this route, this route recedes smoothly
///   with Flutter's [secondaryAnimation]: scales to [KModal.sheetRecedeScale]
///   around its top-center, translates vertically so its top edge sits
///   [KModal.sheetPeekHeight] above the child's top edge, blends its fill to
///   [KModal.sheetRecedeSurface], and excludes pointer hits, focus and
///   semantics. When a second stacked level opens above its child (depth 2),
///   this sheet fades to opacity 0.
class KStackedSheetRoute<T> extends ModalBottomSheetRoute<T>
    implements KModalSheetSurface {
  KStackedSheetRoute({
    required WidgetBuilder builder,
    required ColorScheme scheme,
    this.stacked = false,
    this.isReplacement = false,
    super.capturedThemes,
    super.barrierLabel,
    super.barrierOnTapHint,
    Color? backgroundColor,
    super.elevation,
    ShapeBorder? shape,
    Clip? clipBehavior,
    super.constraints,
    Color? modalBarrierColor,
    super.isDismissible = true,
    super.enableDrag = true,
    super.showDragHandle,
    super.isScrollControlled = true,
    super.scrollControlDisabledMaxHeightRatio,
    super.settings,
    super.requestFocus,
    super.transitionAnimationController,
    super.anchorPoint,
    super.useSafeArea = true,
    super.sheetAnimationStyle,
  }) : _sheetScheme = scheme,
       super(
         builder: (context) => _StackedSheetSurface(
           route: ModalRoute.of(context)! as KStackedSheetRoute<dynamic>,
           builder: builder,
         ),
         backgroundColor: backgroundColor ?? KModal.sheetSurface(scheme),
         shape: shape ?? KModal.sheetShape,
         clipBehavior: clipBehavior ?? Clip.antiAlias,
         modalBarrierColor: stacked
             ? KModalScrim.of(scheme, KModalScrim.none)
             : (modalBarrierColor ?? KModalScrim.of(scheme, KModalScrim.light)),
       );

  final ColorScheme _sheetScheme;

  /// Whether this sheet is a stacked child over a parent sheet.
  final bool stacked;

  /// Whether this sheet was pushed via `Navigator.pushReplacement` to replace
  /// an existing stacked child without un-receding the parent underneath.
  final bool isReplacement;

  KStackedSheetRoute<dynamic>? _nextStacked;
  KStackedSheetRoute<dynamic>? _previousStacked;
  KDesktopDialogStackMixin<dynamic>? _dialogCandidate;

  // A full-screen page can turn into a box without another route push.
  ModalRoute<dynamic>? get _nextDialogOverlay {
    final route = _dialogCandidate;
    return route != null &&
            (route.isDesktopDialogSurface || route is RawDialogRoute<dynamic>)
        ? route
        : null;
  }

  set _nextDialogOverlay(KDesktopDialogStackMixin<dynamic>? route) {
    if (identical(route, _dialogCandidate)) return;
    _dialogCandidate?.dialogVisualChange.removeListener(_onDialogOverlayTick);
    _dialogCandidate = route;
    route?.dialogVisualChange.addListener(_onDialogOverlayTick);
  }

  double _dialogBase = 0;
  double? _dialogReverseScale;
  KDesktopDialogStackMixin<dynamic>? _prevDialogBox;
  Listenable? _listenedPrevDialogBox;
  Animation<double>? _listenedPrevDialogBoxAnim;
  bool _lastLiveHasDialogBoxBelow = false;
  KStackedSheetRoute<dynamic>? _replacingNext;
  KStackedSheetRoute<dynamic>? _replacingOwner;
  double? _replaceFromHeight;
  double _replaceBaseRecede = 1.0;
  KStackedSheetRoute<dynamic>? _dismissingNext;
  double? _dismissFromHeight;
  double _dismissBaseRecede = 0.0;
  double _dismissStartAnim = 0.0;
  double? _measuredHeight;
  bool _disposed = false;

  Animation<double>? _listenedSecondary;
  Animation<double>? _listenedGrandchild;
  Animation<double>? _listenedReplacement;
  Animation<double>? _listenedDismissal;
  Animation<double>? _listenedDialogOverlay;

  final _Signal _visualChange = _Signal();
  final Set<VoidCallback> _paintListeners = {};

  /// Actual laid-out height of this sheet's [BottomSheet] content, or null
  /// before its first layout pass.
  double? get measuredHeight => _measuredHeight;

  /// True while a stacked child sheet or mobile dialog sits on top of this
  /// sheet and this sheet is not the current route.
  bool get isCoveredByStackedChild =>
      (_nextStacked != null ||
          _replacingNext != null ||
          _nextDialogOverlay != null) &&
      !isCurrent;

  /// Progress `t` in `[0, 1]` of the stacked child directly above this sheet.
  double get recedeProgress {
    final dismiss = _dismissingNext;
    if (dismiss != null) {
      final cur = (dismiss.animation?.value ?? 0.0).clamp(0.0, 1.0);
      if (_dismissStartAnim <= 0) return 0;
      final frac = (cur / _dismissStartAnim).clamp(0.0, 1.0);
      return (_dismissBaseRecede * frac).clamp(0.0, 1.0);
    }
    final dialog = _nextDialogOverlay;
    if (dialog != null) {
      final progress = dialog.animation?.value ?? 0;
      final reverse = _dialogReverseScale;
      if (reverse != null) return (reverse * progress).clamp(0.0, 1.0);
      return _dialogBase + (1 - _dialogBase) * progress;
    }
    if (_nextStacked == null && _replacingNext == null) return 0;
    final rep = _replacingNext;
    if (rep != null) {
      final p = (rep.animation?.value ?? 1.0).clamp(0.0, 1.0);
      return (_replaceBaseRecede + (1.0 - _replaceBaseRecede) * p).clamp(
        0.0,
        1.0,
      );
    }
    return (secondaryAnimation?.value ?? 0).clamp(0.0, 1.0);
  }

  /// Progress `u` in `[0, 1]` of a second stacked level above this sheet's
  /// child (0 when only 1 child is open or during a child replacement).
  double get grandchildProgress {
    final next = _nextStacked;
    if (next == null || _replacingNext != null || _dismissingNext != null) {
      return 0;
    }
    return next.recedeProgress;
  }

  /// Total fractional depth above this sheet in `[0, 2]`.
  double get depthAbove =>
      (recedeProgress + grandchildProgress).clamp(0.0, 2.0);

  /// Opacity of this sheet: 1 when front or 1 level back, fading to 0 as a
  /// second stacked level opens above its child.
  double get recedeOpacity => (1.0 - grandchildProgress).clamp(0.0, 1.0);

  /// Resting top edge Y of this sheet in viewport coordinates (`0` = top of
  /// screen), accounting for any stacked child above it. Returns null before
  /// layout.
  double? restingTop(double screenHeight) {
    final h = _measuredHeight;
    if (h == null) return null;
    final ownTop = screenHeight - h;
    final t = recedeProgress;
    if (t <= 0) return ownTop;
    final targetTop = _targetTopWithChild(screenHeight);
    if (targetTop == null) return ownTop;
    return ownTop + (targetTop - ownTop) * t;
  }

  double? _currentEffectiveChildHeight() {
    final dismiss = _dismissingNext;
    if (dismiss != null) {
      return _dismissFromHeight ?? dismiss._measuredHeight;
    }
    final rep = _replacingNext;
    if (rep != null) {
      final oldH = _replaceFromHeight ?? _nextStacked?._measuredHeight;
      final newH = rep._measuredHeight;
      final p = (rep.animation?.value ?? 1.0).clamp(0.0, 1.0);
      if (oldH != null && newH != null) {
        return oldH + (newH - oldH) * p;
      }
      return newH ?? oldH;
    }
    return _nextStacked?._measuredHeight;
  }

  double? _targetTopWithChild(double screenHeight) {
    final dismiss = _dismissingNext;
    if (dismiss != null) {
      final h = _dismissFromHeight ?? dismiss._measuredHeight;
      if (h == null) return null;
      return (screenHeight - h) - KModal.sheetPeekHeight;
    }
    final rep = _replacingNext;
    final next = _nextStacked;
    if (rep != null) {
      final oldH = _replaceFromHeight ?? next?._measuredHeight;
      final newH = rep._measuredHeight;
      final oldTop = oldH == null ? null : screenHeight - oldH;
      final newTop = newH == null ? null : screenHeight - newH;
      final p = (rep.animation?.value ?? 1.0).clamp(0.0, 1.0);
      final double? childTop;
      if (oldTop != null && newTop != null) {
        childTop = oldTop + (newTop - oldTop) * p;
      } else {
        childTop = newTop ?? oldTop;
      }
      return childTop == null ? null : childTop - KModal.sheetPeekHeight;
    }
    if (next == null) return null;
    final nextRest = next.restingTop(screenHeight);
    if (nextRest == null) return null;
    final nextDepth = next.recedeProgress;
    return nextRest - KModal.sheetPeekHeight * (1.0 - nextDepth);
  }

  void _reportHeight(double height) {
    if (_disposed || _measuredHeight == height) return;
    _measuredHeight = height;
    _notifyPaintChain();
  }

  void _addPaintListener(VoidCallback listener) {
    _paintListeners.add(listener);
  }

  void _removePaintListener(VoidCallback listener) {
    _paintListeners.remove(listener);
  }

  void _notifyPaintChain() {
    if (_disposed) return;
    for (final listener in List<VoidCallback>.of(_paintListeners)) {
      listener();
    }
    _previousStacked?._notifyPaintChain();
    _replacingOwner?._notifyPaintChain();
  }

  void _onAnimationTick() {
    if (_disposed) return;
    _visualChange.ping();
    _notifyPaintChain();
  }

  void _onDialogOverlayTick() {
    if (_disposed) return;
    _visualChange.ping();
    for (
      var parent = _previousStacked;
      parent != null;
      parent = parent._previousStacked
    ) {
      parent._visualChange.ping();
    }
    _notifyPaintChain();
  }

  void _onReplacementStatus(AnimationStatus status) {
    if (_disposed) return;
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      _detachReplacement();
      _notifyStructureAndAncestors();
    }
  }

  void _onDismissalStatus(AnimationStatus status) {
    if (_disposed) return;
    if (status == AnimationStatus.dismissed ||
        status == AnimationStatus.completed) {
      _detachDismissal();
      _notifyStructureAndAncestors();
    }
  }

  void _syncListeners() {
    if (_disposed) return;
    final wantedSecondary = _nextStacked != null ? secondaryAnimation : null;
    if (!identical(_listenedSecondary, wantedSecondary)) {
      _listenedSecondary?.removeListener(_onAnimationTick);
      _listenedSecondary = wantedSecondary;
      _listenedSecondary?.addListener(_onAnimationTick);
    }

    final wantedGrandchild =
        (_nextStacked != null &&
            _replacingNext == null &&
            _dismissingNext == null)
        ? _nextStacked!.secondaryAnimation
        : null;
    if (!identical(_listenedGrandchild, wantedGrandchild)) {
      _listenedGrandchild?.removeListener(_onAnimationTick);
      _listenedGrandchild = wantedGrandchild;
      _listenedGrandchild?.addListener(_onAnimationTick);
    }

    final wantedReplacement = _replacingNext?.animation;
    if (!identical(_listenedReplacement, wantedReplacement)) {
      _listenedReplacement?.removeListener(_onAnimationTick);
      _listenedReplacement?.removeStatusListener(_onReplacementStatus);
      _listenedReplacement = wantedReplacement;
      _listenedReplacement?.addListener(_onAnimationTick);
      _listenedReplacement?.addStatusListener(_onReplacementStatus);
    }

    final wantedDismissal = _dismissingNext?.animation;
    if (!identical(_listenedDismissal, wantedDismissal)) {
      _listenedDismissal?.removeListener(_onAnimationTick);
      _listenedDismissal?.removeStatusListener(_onDismissalStatus);
      _listenedDismissal = wantedDismissal;
      _listenedDismissal?.addListener(_onAnimationTick);
      _listenedDismissal?.addStatusListener(_onDismissalStatus);
    }

    final wantedDialogOverlay = _dialogCandidate?.animation;
    if (!identical(_listenedDialogOverlay, wantedDialogOverlay)) {
      _listenedDialogOverlay?.removeListener(_onDialogOverlayTick);
      _listenedDialogOverlay = wantedDialogOverlay;
      _listenedDialogOverlay?.addListener(_onDialogOverlayTick);
    }
  }

  void _beginReplacement(
    KStackedSheetRoute<dynamic> replacement, {
    double? fromHeight,
  }) {
    if (_disposed || identical(_replacingNext, replacement)) return;
    if (replacement.animation?.status == AnimationStatus.completed) return;
    // Capture the live interpolated geometry before changing replacement owner
    // so an interrupted replacement continues from the current parent position.
    final capturedHeight =
        _currentEffectiveChildHeight() ??
        fromHeight ??
        _nextStacked?._measuredHeight;
    final capturedRecede = recedeProgress;
    _detachDismissal();
    _replaceFromHeight = capturedHeight;
    _replaceBaseRecede = capturedRecede;
    _replacingNext?._replacingOwner = null;
    _replacingNext = replacement;
    replacement._replacingOwner = this;
    _syncListeners();
    _visualChange.ping();
    _notifyPaintChain();
  }

  void _notifyStructureAndAncestors() {
    if (_disposed) return;
    _syncListeners();
    _visualChange.ping();
    _notifyPaintChain();
    _previousStacked?._notifyStructureAndAncestors();
  }

  void _detachNext() {
    final prevNext = _nextStacked;
    if (prevNext != null && identical(prevNext._previousStacked, this)) {
      prevNext._previousStacked = null;
    }
    _nextStacked = null;
  }

  void _detachReplacement() {
    final rep = _replacingNext;
    if (rep != null && identical(rep._replacingOwner, this)) {
      rep._replacingOwner = null;
    }
    _replacingNext = null;
    _replaceFromHeight = null;
  }

  void _detachDismissal() {
    _dismissingNext = null;
    _dismissFromHeight = null;
    _dismissBaseRecede = 0.0;
    _dismissStartAnim = 0.0;
  }

  bool get _isSelfSheetLeaving {
    final status = animation?.status;
    return status == AnimationStatus.reverse ||
        status == AnimationStatus.dismissed;
  }

  bool get _liveHasDialogBoxBelow {
    final prev = _prevDialogBox;
    if (prev == null || !prev.isDesktopDialogSurface || !prev.isActive) {
      return false;
    }
    final status = prev.animation?.status;
    return status != AnimationStatus.reverse &&
        status != AnimationStatus.dismissed;
  }

  /// True when an active, non-popping centred overlay box (such as
  /// `KPullPageRoute` at 600–1199 dp) sits directly below this sheet, so this
  /// sheet shares that box's scrim instead of drawing a second dark barrier.
  bool get _hasDialogBoxBelow {
    if (stacked) return false;
    if (_isSelfSheetLeaving) return _lastLiveHasDialogBoxBelow;
    _lastLiveHasDialogBoxBelow = _liveHasDialogBoxBelow;
    return _lastLiveHasDialogBoxBelow;
  }

  void _onPrevDialogBoxChanged() {
    if (_disposed) return;
    _visualChange.ping();
  }

  void _onPrevDialogBoxStatus(AnimationStatus status) {
    if (_disposed) return;
    _visualChange.ping();
  }

  void _syncPrevDialogBoxListeners() {
    if (_disposed) return;
    final wantedSignal = _prevDialogBox?.dialogVisualChange;
    if (!identical(_listenedPrevDialogBox, wantedSignal)) {
      _listenedPrevDialogBox?.removeListener(_onPrevDialogBoxChanged);
      _listenedPrevDialogBox = wantedSignal;
      _listenedPrevDialogBox?.addListener(_onPrevDialogBoxChanged);
    }
    final wantedAnim = _prevDialogBox?.animation;
    if (!identical(_listenedPrevDialogBoxAnim, wantedAnim)) {
      _listenedPrevDialogBoxAnim?.removeStatusListener(_onPrevDialogBoxStatus);
      _listenedPrevDialogBoxAnim = wantedAnim;
      _listenedPrevDialogBoxAnim?.addStatusListener(_onPrevDialogBoxStatus);
    }
  }

  /// Move the sheet stack's one scrim to the active mobile dialog barrier.
  /// Keep it there during reverse, until the dialog has actually disappeared.
  bool lendsScrimTo(ModalRoute<dynamic> dialog) =>
      identical(_nextDialogOverlay, dialog) && _lendsScrim;

  Listenable get sheetVisualChange => _visualChange;

  bool get _lendsScrim {
    final dialog = _dialogCandidate;
    if (dialog == null ||
        dialog is! RawDialogRoute<dynamic> ||
        dialog.isDesktopDialogSurface) {
      return false;
    }
    return dialog.animation?.status != AnimationStatus.dismissed;
  }

  bool get _transparentBarrier =>
      _hasDialogBoxBelow ||
      _lendsScrim ||
      (_nextStacked?._transparentBarrier ?? false);

  @override
  Color get barrierColor => _transparentBarrier
      ? KModalScrim.of(_sheetScheme, KModalScrim.none)
      : super.barrierColor;

  @override
  Widget buildModalBarrier() => ListenableBuilder(
    listenable: _visualChange,
    builder: (context, _) {
      if (_transparentBarrier) {
        return ModalBarrier(
          color: KModalScrim.of(_sheetScheme, KModalScrim.none),
          dismissible: barrierDismissible,
          semanticsLabel: barrierLabel,
          barrierSemanticsDismissible: semanticsDismissible,
          semanticsOnTapHint: barrierOnTapHint,
        );
      }
      return super.buildModalBarrier();
    },
  );

  @override
  void didChangePrevious(Route<dynamic>? previousRoute) {
    super.didChangePrevious(previousRoute);
    if (_disposed) return;
    _prevDialogBox =
        previousRoute is KDesktopDialogStackMixin<dynamic> &&
            previousRoute is! KStackedSheetRoute<dynamic>
        ? previousRoute
        : null;
    if (!_isSelfSheetLeaving) {
      _lastLiveHasDialogBoxBelow = _liveHasDialogBoxBelow;
    }
    _syncPrevDialogBoxListeners();
    _visualChange.ping();
  }

  @override
  void didChangeNext(Route<dynamic>? nextRoute) {
    super.didChangeNext(nextRoute);
    if (_disposed) return;

    if (nextRoute is KStackedSheetRoute<dynamic> && nextRoute.stacked) {
      _nextDialogOverlay = null;
      if (nextRoute.isReplacement &&
          stacked &&
          !identical(_replacingNext, nextRoute)) {
        // This child route is being replaced by `nextRoute`: keep the parent
        // receded without treating `nextRoute` as a level-2 grandchild.
        _detachNext();
        (_previousStacked ?? _replacingOwner)?._beginReplacement(
          nextRoute,
          fromHeight: _measuredHeight,
        );
        _notifyStructureAndAncestors();
        return;
      }
      if (identical(_dismissingNext, nextRoute)) {
        if (!identical(_nextStacked, nextRoute)) {
          _detachNext();
          _nextStacked = nextRoute;
          nextRoute._previousStacked = this;
        }
        if (nextRoute.animation?.status == AnimationStatus.dismissed) {
          _detachDismissal();
        }
      } else if (identical(_replacingNext, nextRoute)) {
        if (!identical(_nextStacked, nextRoute)) {
          _detachNext();
          _nextStacked = nextRoute;
          nextRoute._previousStacked = this;
        }
        if (nextRoute.animation?.status == AnimationStatus.completed) {
          _detachReplacement();
        }
      } else if (!identical(_nextStacked, nextRoute)) {
        final prevHeight = _nextStacked?._measuredHeight;
        final replacing = nextRoute.isReplacement && _nextStacked != null;
        if (replacing) {
          _beginReplacement(nextRoute, fromHeight: prevHeight);
        } else {
          _detachReplacement();
          _detachDismissal();
        }
        _detachNext();
        _nextStacked = nextRoute;
        nextRoute._previousStacked = this;
      } else {
        _detachReplacement();
        _detachDismissal();
      }
    } else if (!_isSelfSheetLeaving &&
        nextRoute is KDesktopDialogStackMixin<dynamic> &&
        nextRoute is! KStackedSheetRoute<dynamic>) {
      _detachNext();
      _detachReplacement();
      _detachDismissal();
      if (!identical(_dialogCandidate, nextRoute)) {
        // A new dialog can interrupt the previous one's reverse animation.
        _dialogBase = _nextDialogOverlay == null ? 0 : recedeProgress;
        _dialogReverseScale = null;
        _nextDialogOverlay = nextRoute;
      }
    } else {
      _detachNext();
      _detachReplacement();
      _detachDismissal();
      _nextDialogOverlay = null;
    }
    _notifyStructureAndAncestors();
  }

  @override
  void didPopNext(Route<dynamic> nextRoute) {
    super.didPopNext(nextRoute);
    if (_disposed) return;
    if (identical(_nextDialogOverlay, nextRoute)) {
      final progress = _nextDialogOverlay!.animation?.value ?? 0;
      _dialogReverseScale = progress > 0 ? recedeProgress / progress : 0;
    }
    if (identical(_replacingNext, nextRoute)) {
      final capturedHeight = _currentEffectiveChildHeight();
      final capturedRecede = recedeProgress;
      _detachReplacement();
      if (nextRoute is KStackedSheetRoute<dynamic> && nextRoute.stacked) {
        _detachNext();
        _nextStacked = nextRoute;
        nextRoute._previousStacked = this;
        final anim = nextRoute.animation;
        final startAnim = (anim?.value ?? 0.0).clamp(0.0, 1.0);
        if (anim != null &&
            startAnim > 0 &&
            anim.status != AnimationStatus.dismissed) {
          // Drive the parent smoothly from its interrupted replacement geometry
          // back to rest using the popping route's animation, avoiding the
          // stale TrainHoppingAnimation snap on secondaryAnimation.
          _dismissingNext = nextRoute;
          _dismissFromHeight = capturedHeight;
          _dismissBaseRecede = capturedRecede;
          _dismissStartAnim = startAnim;
        }
      }
    }
    _notifyStructureAndAncestors();
  }

  @override
  void dispose() {
    _disposed = true;
    _listenedSecondary?.removeListener(_onAnimationTick);
    _listenedGrandchild?.removeListener(_onAnimationTick);
    _listenedReplacement?.removeListener(_onAnimationTick);
    _listenedReplacement?.removeStatusListener(_onReplacementStatus);
    _listenedDismissal?.removeListener(_onAnimationTick);
    _listenedDismissal?.removeStatusListener(_onDismissalStatus);
    _listenedDialogOverlay?.removeListener(_onDialogOverlayTick);
    _listenedPrevDialogBox?.removeListener(_onPrevDialogBoxChanged);
    _listenedPrevDialogBoxAnim?.removeStatusListener(_onPrevDialogBoxStatus);
    _listenedSecondary = null;
    _listenedGrandchild = null;
    _listenedReplacement = null;
    _listenedDismissal = null;
    _listenedDialogOverlay = null;
    _listenedPrevDialogBox = null;
    _listenedPrevDialogBoxAnim = null;
    _prevDialogBox = null;
    _nextDialogOverlay = null;
    _detachNext();
    _detachReplacement();
    _detachDismissal();
    if (identical(_previousStacked?._nextStacked, this)) {
      _previousStacked!._nextStacked = null;
    }
    _previousStacked = null;
    if (identical(_replacingOwner?._replacingNext, this)) {
      _replacingOwner!._replacingNext = null;
    }
    _replacingOwner = null;
    _paintListeners.clear();
    _visualChange.dispose();
    super.dispose();
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final double? maxStackedHeight;
    if (stacked) {
      final topInset = math.max(
        MediaQuery.paddingOf(context).top,
        MediaQuery.viewPaddingOf(context).top,
      );
      maxStackedHeight = math.max(
        0.0,
        MediaQuery.sizeOf(context).height -
            topInset -
            KModal.sheetStatusBarGap -
            KModal.sheetPeekHeight,
      );
    } else {
      maxStackedHeight = null;
    }

    final page = KStackedSheetScope(
      maxStackedHeight: maxStackedHeight,
      child: super.buildPage(context, animation, secondaryAnimation),
    );

    return _SheetRecedeHost(route: this, child: page);
  }
}

/// Hosts a [KStackedSheetRoute] page with recede semantics/focus/pointer
/// exclusion, saving and restoring the route's primary focus across
/// `ExcludeFocus` transitions (matching desktop dialog stacking).
class _SheetRecedeHost extends StatefulWidget {
  const _SheetRecedeHost({required this.route, required this.child});

  final KStackedSheetRoute<dynamic> route;
  final Widget child;

  @override
  State<_SheetRecedeHost> createState() => _SheetRecedeHostState();
}

class _SheetRecedeHostState extends State<_SheetRecedeHost> {
  FocusNode? _savedFocus;
  bool _wasCovered = false;

  @override
  void initState() {
    super.initState();
    _wasCovered = widget.route.isCoveredByStackedChild;
    widget.route._visualChange.addListener(_onVisualChange);
  }

  @override
  void didUpdateWidget(covariant _SheetRecedeHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.route, widget.route)) {
      oldWidget.route._visualChange.removeListener(_onVisualChange);
      widget.route._visualChange.addListener(_onVisualChange);
    }
  }

  @override
  void dispose() {
    widget.route._visualChange.removeListener(_onVisualChange);
    _savedFocus = null;
    super.dispose();
  }

  bool _isInsideScope(FocusNode node, FocusScopeNode scope) {
    FocusNode? cur = node;
    while (cur != null) {
      if (identical(cur, scope)) return true;
      cur = cur.parent;
    }
    return false;
  }

  void _onVisualChange() {
    if (!mounted) return;
    final scope = FocusScope.of(context);
    final covered = widget.route.isCoveredByStackedChild;
    if (covered && !_wasCovered) {
      final primary = FocusManager.instance.primaryFocus;
      if (primary != null &&
          !identical(primary, scope) &&
          _isInsideScope(primary, scope)) {
        _savedFocus = primary;
      }
    } else if (!covered && _wasCovered) {
      final saved = _savedFocus;
      _savedFocus = null;
      if (saved != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted ||
              widget.route.isCoveredByStackedChild ||
              !widget.route.isCurrent) {
            return;
          }
          final currentScope = FocusScope.of(context);
          final current = FocusManager.instance.primaryFocus;
          final alreadyInRoute =
              current != null &&
              !identical(current, currentScope) &&
              _isInsideScope(current, currentScope);
          if (!alreadyInRoute &&
              saved.context?.mounted == true &&
              saved.canRequestFocus) {
            saved.requestFocus();
          }
        });
      }
    }
    _wasCovered = covered;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final covered = widget.route.isCoveredByStackedChild;
    final opacity = widget.route.recedeOpacity;
    return ExcludeSemantics(
      excluding: covered,
      child: ExcludeFocus(
        excluding: covered,
        child: IgnorePointer(
          ignoring: covered,
          child: Opacity(
            opacity: opacity,
            child: _RecedingSheetTransform(
              route: widget.route,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Exposes the maximum height available to a stacked child sheet (computed
/// above [SafeArea] so the status bar inset is never lost).
class KStackedSheetScope extends InheritedWidget {
  const KStackedSheetScope({
    super.key,
    required this.maxStackedHeight,
    required super.child,
  });

  final double? maxStackedHeight;

  static double? maxStackedHeightOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<KStackedSheetScope>()
      ?.maxStackedHeight;

  @override
  bool updateShouldNotify(KStackedSheetScope oldWidget) =>
      maxStackedHeight != oldWidget.maxStackedHeight;
}

class _Signal extends ChangeNotifier {
  void ping() => notifyListeners();
}

class _StackedSheetSurface extends StatelessWidget {
  const _StackedSheetSurface({required this.route, required this.builder});

  final KStackedSheetRoute<dynamic> route;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    final content = Builder(builder: builder);
    return _SheetHeightProbe(
      onHeight: route._reportHeight,
      child: ListenableBuilder(
        listenable: route._visualChange,
        builder: (context, child) {
          final t = route.recedeProgress;
          final Color color;
          if (t <= 0) {
            color = Colors.transparent;
          } else {
            final scheme = Theme.of(context).colorScheme;
            color = Color.lerp(
              KModal.sheetSurface(scheme),
              KModal.sheetRecedeSurface(scheme),
              t,
            )!;
          }
          return ColoredBox(color: color, child: child);
        },
        child: content,
      ),
    );
  }
}

class _SheetHeightProbe extends SingleChildRenderObjectWidget {
  const _SheetHeightProbe({required this.onHeight, required super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSheetHeightProbe(onHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSheetHeightProbe renderObject,
  ) {
    renderObject.onHeight = onHeight;
  }
}

class _RenderSheetHeightProbe extends RenderProxyBox {
  _RenderSheetHeightProbe(this.onHeight);

  ValueChanged<double> onHeight;
  double? _lastHeight;

  @override
  void performLayout() {
    super.performLayout();
    final h = size.height;
    if (_lastHeight != h) {
      _lastHeight = h;
      onHeight(h);
    }
  }
}

class _RecedingSheetTransform extends SingleChildRenderObjectWidget {
  const _RecedingSheetTransform({required this.route, required super.child});

  final KStackedSheetRoute<dynamic> route;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderRecedingSheet(route);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderRecedingSheet renderObject,
  ) {
    renderObject.route = route;
  }
}

class _RenderRecedingSheet extends RenderProxyBox {
  _RenderRecedingSheet(this._route);

  KStackedSheetRoute<dynamic> _route;

  set route(KStackedSheetRoute<dynamic> value) {
    if (identical(_route, value)) return;
    if (attached) _route._removePaintListener(_onPaintNeeded);
    _route = value;
    if (attached) _route._addPaintListener(_onPaintNeeded);
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  void _onPaintNeeded() {
    if (!attached) return;
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _route._addPaintListener(_onPaintNeeded);
  }

  @override
  void detach() {
    _route._removePaintListener(_onPaintNeeded);
    super.detach();
  }

  Matrix4? _computeTransform() {
    final depth = _route.depthAbove;
    if (depth <= 0 || !hasSize) return null;
    final h = _route.measuredHeight;
    if (h == null) return null;
    final screenHeight = size.height;
    final rest = _route.restingTop(screenHeight);
    if (rest == null) return null;
    final ownTop = screenHeight - h;
    final dy = rest - ownTop;
    final scale = 1.0 - (1.0 - KModal.sheetRecedeScale) * depth;
    final cx = size.width / 2;
    return Matrix4.identity()
      ..translateByDouble(cx, ownTop + dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1)
      ..translateByDouble(-cx, -ownTop, 0, 1);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    final transform = _computeTransform();
    if (transform == null) {
      layer = null;
      context.paintChild(child!, offset);
      return;
    }
    layer = context.pushTransform(
      needsCompositing,
      offset,
      transform,
      super.paint,
      oldLayer: layer as TransformLayer?,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final m = _computeTransform();
    if (m != null) transform.multiply(m);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final m = _computeTransform();
    if (m == null) return super.hitTestChildren(result, position: position);
    return result.addWithPaintTransform(
      transform: m,
      position: position,
      hitTest: (result, position) =>
          super.hitTestChildren(result, position: position),
    );
  }
}
