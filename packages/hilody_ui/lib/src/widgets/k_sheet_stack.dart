import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../tokens/k_modal.dart';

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
class KStackedSheetRoute<T> extends ModalBottomSheetRoute<T> {
  KStackedSheetRoute({
    required WidgetBuilder builder,
    required ColorScheme scheme,
    this.stacked = false,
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
  }) : super(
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

  /// Whether this sheet is a stacked child over a parent sheet.
  final bool stacked;

  KStackedSheetRoute<dynamic>? _nextStacked;
  KStackedSheetRoute<dynamic>? _previousStacked;
  double? _measuredHeight;
  bool _disposed = false;

  Animation<double>? _listenedSecondary;
  Animation<double>? _listenedGrandchild;

  final _Signal _visualChange = _Signal();
  final Set<VoidCallback> _paintListeners = {};

  /// Actual laid-out height of this sheet's [BottomSheet] content, or null
  /// before its first layout pass.
  double? get measuredHeight => _measuredHeight;

  /// True while a stacked child sheet sits on top of this sheet and this sheet
  /// is not the current route.
  bool get isCoveredByStackedChild => _nextStacked != null && !isCurrent;

  /// Progress `t` in `[0, 1]` of the stacked child directly above this sheet.
  double get recedeProgress {
    if (_nextStacked == null) return 0;
    return (secondaryAnimation?.value ?? 0).clamp(0.0, 1.0);
  }

  /// Progress `u` in `[0, 1]` of a second stacked level above this sheet's
  /// child (0 when only 1 child is open).
  double get grandchildProgress {
    final next = _nextStacked;
    if (next == null) return 0;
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

  double? _targetTopWithChild(double screenHeight) {
    final next = _nextStacked;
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
  }

  void _onAnimationTick() {
    if (_disposed) return;
    _visualChange.ping();
    _notifyPaintChain();
  }

  void _syncListeners() {
    if (_disposed) return;
    final wantedSecondary = _nextStacked != null ? secondaryAnimation : null;
    if (!identical(_listenedSecondary, wantedSecondary)) {
      _listenedSecondary?.removeListener(_onAnimationTick);
      _listenedSecondary = wantedSecondary;
      _listenedSecondary?.addListener(_onAnimationTick);
    }

    final wantedGrandchild = _nextStacked?.secondaryAnimation;
    if (!identical(_listenedGrandchild, wantedGrandchild)) {
      _listenedGrandchild?.removeListener(_onAnimationTick);
      _listenedGrandchild = wantedGrandchild;
      _listenedGrandchild?.addListener(_onAnimationTick);
    }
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

  @override
  void didChangeNext(Route<dynamic>? nextRoute) {
    super.didChangeNext(nextRoute);
    if (_disposed) return;

    if (nextRoute is KStackedSheetRoute<dynamic> && nextRoute.stacked) {
      if (!identical(_nextStacked, nextRoute)) {
        _detachNext();
        _nextStacked = nextRoute;
        nextRoute._previousStacked = this;
      }
    } else {
      _detachNext();
    }
    _notifyStructureAndAncestors();
  }

  @override
  void didPopNext(Route<dynamic> nextRoute) {
    super.didPopNext(nextRoute);
    if (_disposed) return;
    _notifyStructureAndAncestors();
  }

  @override
  void dispose() {
    _disposed = true;
    _listenedSecondary?.removeListener(_onAnimationTick);
    _listenedGrandchild?.removeListener(_onAnimationTick);
    _listenedSecondary = null;
    _listenedGrandchild = null;
    _detachNext();
    if (identical(_previousStacked?._nextStacked, this)) {
      _previousStacked!._nextStacked = null;
    }
    _previousStacked = null;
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

    return ListenableBuilder(
      listenable: _visualChange,
      builder: (context, child) {
        final covered = isCoveredByStackedChild;
        final opacity = recedeOpacity;
        return ExcludeSemantics(
          excluding: covered,
          child: ExcludeFocus(
            excluding: covered,
            child: IgnorePointer(
              ignoring: covered,
              child: Opacity(
                opacity: opacity,
                child: _RecedingSheetTransform(route: this, child: child!),
              ),
            ),
          ),
        );
      },
      child: page,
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
