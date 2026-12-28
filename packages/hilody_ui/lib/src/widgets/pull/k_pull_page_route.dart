import 'dart:math' as math;
import 'dart:ui' show FlutterView, lerpDouble;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_modal.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_panel_feel.dart';
import '../k_dialog_stack.dart';
import '../morph/k_morph_frame.dart';
import 'k_pull_area.dart';
import 'k_pull_controller.dart';

/// Where on the screen a page grows out of, and what is drawn there.
typedef KGrowsFrom = ({Rect place, Widget icon});

/// A page that slides up and can be pulled down from areas chosen by its content.
/// At [boxFromWidth] and above it instead fades and leaves the route below visible.
class KPullPageRoute<T> extends PopupRoute<T> with KDesktopDialogStackMixin<T> {
  KPullPageRoute({
    this._builder,
    this.boxFromWidth,
    this._barrierLabel,
    this.growsFrom,
    super.settings,
  });

  /// With a value the page grows from there to the window instead of sliding
  /// up. It is pulled and left like any other, except while it grows: a pull is
  /// refused, and leaving takes the shape as it is down and off the screen.
  /// Slides all the same for a screen reader, which finds little in a small
  /// shape.
  final KGrowsFrom? growsFrom;

  final double? boxFromWidth;
  final WidgetBuilder? _builder;
  final String? _barrierLabel;

  /// Override instead of supplying a builder when the content needs this route.
  @protected
  Widget buildContent(BuildContext context) => _builder!(context);

  /// Starts a pull only on a current page with another route under it.
  static KPullDrag startPullOf(BuildContext context) {
    final route = ModalRoute.of(context);
    return route is KPullPageRoute ? route._startPull() : KPullDrag.dead;
  }

  /// The nearest modal route's drag state, or null outside a pull-down route.
  static ValueListenable<bool>? pullingOf(BuildContext context) {
    final route = ModalRoute.of(context);
    return route is KPullPageRoute ? route.pulling : null;
  }

  ValueListenable<bool> get pulling => _pulling;
  final _pulling = ValueNotifier(false);
  final _moving = ValueNotifier(false);
  late final KPullController _pull;
  late final _boxOpacity = animation!.drive(
    CurveTween(curve: KMotion.dialogCurve),
  );
  late final FlutterView _view;
  late final _metrics = KModalMetricsObserver(_didChangeMetrics);
  late Size _lastSize;
  int? _pointer;
  KPullDrag? _drag;
  bool _popped = false;
  bool _vanished = false;
  double _popDpPerSecond = 0;

  /// Pushed out of [growsFrom]. It decides the shape of the tree for as long as
  /// the route lives, or the page would be built again on the way.
  var _grew = false;

  /// Not yet as large as the window.
  var _growing = false;

  /// The animation's value when the page was left while growing.
  double? _leftAt;

  Size get _windowSize => _view.physicalSize / _view.devicePixelRatio;
  bool get _isPage => boxFromWidth == null || _windowSize.width < boxFromWidth!;
  bool get _reducedMotion =>
      MediaQuery.maybeDisableAnimationsOf(navigator!.context) ?? false;

  @override
  bool get isDesktopDialogSurface => controller != null && !_isPage;

  @override
  bool get vanished => _vanished;

  @override
  bool get opaque => _isPage && !_pull.dragging;
  @override
  bool get barrierDismissible => false;
  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => _barrierLabel;
  @override
  Duration get transitionDuration =>
      _reducedMotion ? Duration.zero : KMotion.dialogIn;
  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) => false;
  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) => false;

  @override
  AnimationController createAnimationController() {
    // The overlay asks for opacity during install, before buildPage.
    _view = View.of(navigator!.context);
    _lastSize = _windowSize;
    final animation = super.createAnimationController();
    _pull = KPullController(
      animation: animation,
      dpPerStep: (_) => math.max(1.0, _windowSize.height),
    );
    return animation;
  }

  @override
  Simulation? createSimulation({required bool forward}) =>
      !_isPage || _reducedMotion
      ? null
      : _FromFirstFrame(
          _pull.simulationTo(
            forward ? 1 : 0,
            dpPerSecond: forward ? 0 : _popDpPerSecond,
            spring: forward && _growing ? KSpring.gentle : null,
          ),
        );

  @override
  void install() {
    super.install();
    WidgetsBinding.instance.addObserver(_metrics);
    animation!.addStatusListener(_statusChanged);
  }

  void _statusChanged(AnimationStatus status) {
    if (status.isCompleted) _growing = false;
    _syncOpaque();
  }

  // A finger at the top can reverse direction again. Keep the layer below
  // awake until release, even when the animation has already completed.
  void _syncOpaque() {
    final complete = animation!.isCompleted;
    overlayEntries.first.opaque = complete && opaque;
    _moving.value = _isPage && (_pull.dragging || !complete);
  }

  KPullDrag _startPull() {
    if (!_isPage ||
        _popped ||
        _growing ||
        !isCurrent ||
        isFirst ||
        _pull.dragging) {
      return KPullDrag.dead;
    }
    // A metrics change can cancel the pull before MediaQuery updates.
    final animateCancel = !_reducedMotion;
    // A caught opening page still snaps relative to the open end.
    final drag = _pull.dragStart(
      origin: 1,
      limit: 1,
      min: 0,
      max: 1,
      onRelease: _release,
      onCancel: () => _springBack(animate: animateCancel),
    );
    _drag = drag;
    _pulling.value = true;
    _syncOpaque();
    return drag;
  }

  void _release(int target, double speed) {
    _pulling.value = false;
    if (target == 0 && isCurrent && !_popped) {
      _popDpPerSecond = speed;
      try {
        navigator!.pop();
      } finally {
        _popDpPerSecond = 0;
      }
      // A page delegate or local history entry may have refused the pop.
      _springBack();
    } else {
      _springBack(speed: speed);
    }
  }

  void _springBack({double speed = 0, bool? animate}) {
    _pulling.value = false;
    if (_popped || !isActive) return;
    _pull.settle(1, dpPerSecond: speed, animate: animate ?? !_reducedMotion);
    _syncOpaque();
  }

  void _interrupt() {
    _pull.interrupt();
    _pulling.value = false;
    _moving.value = false;
  }

  void _syncDurations() {
    controller!
      ..duration = transitionDuration
      ..reverseDuration = reverseTransitionDuration;
  }

  @override
  TickerFuture didPush() {
    _syncDurations();
    _grew = _growing =
        growsFrom != null &&
        _isPage &&
        !_reducedMotion &&
        !(MediaQuery.maybeAccessibleNavigationOf(navigator!.context) ?? false);
    return super.didPush();
  }

  @override
  bool didPop(T? result) {
    // LocalHistoryRoute consumes this pop without starting a transition.
    if (willHandlePopInternally) return super.didPop(result);
    _popped = true;
    _interrupt();
    if (_growing) _leftAt = controller!.value;
    _syncDurations();
    return super.didPop(result);
  }

  @override
  void didComplete(T? result) {
    // removeRoute skips didPop and has no reverse transition.
    if (!_popped && controller != null) {
      _popped = _vanished = true;
      _interrupt();
      controller!.value = 0;
    }
    super.didComplete(result);
  }

  @override
  void didChangePrevious(Route<dynamic>? previousRoute) {
    super.didChangePrevious(previousRoute);
    handleDialogDidChangePrevious(previousRoute);
  }

  @override
  void didChangeNext(Route<dynamic>? nextRoute) {
    super.didChangeNext(nextRoute);
    handleDialogDidChangeNext(nextRoute);
    if (nextRoute != null) _drag?.cancel();
  }

  @override
  void didPopNext(Route<dynamic> nextRoute) {
    super.didPopNext(nextRoute);
    handleDialogDidPopNext(nextRoute);
  }

  void _didChangeMetrics() {
    final previous = _lastSize;
    _lastSize = _windowSize;
    if (previous == _lastSize) return;
    final threshold = boxFromWidth;
    if (threshold == null || (previous.width < threshold) == _isPage) {
      _drag?.cancel();
      return;
    }
    // Reveal the background before the first frame that can paint a box.
    overlayEntries.first.opaque = false;
    _interrupt();
    controller!.value = !_popped && isActive ? 1 : 0;
    changedInternalState();
    notifyDesktopDialogSurfaceChanged();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (isActive && !_popped) _syncOpaque();
    });
  }

  @override
  void dispose() {
    handleDialogDispose();
    WidgetsBinding.instance.removeObserver(_metrics);
    animation?.removeStatusListener(_statusChanged);
    // A route discarded before installation never created its pull controller.
    if (controller != null) _pull.dispose();
    _pulling.dispose();
    _moving.dispose();
    super.dispose();
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    // A recognizer can win on down or after a move. Listener sees that
    // event first, then the active pull keeps its pointer until release.
    void trackPointer(PointerEvent event) {
      if (!_pull.dragging) _pointer = event.pointer;
    }

    return Listener(
      onPointerDown: trackPointer,
      onPointerMove: trackPointer,
      onPointerUp: (event) {
        if (_pointer == event.pointer) _pointer = null;
      },
      onPointerCancel: (event) {
        if (_pointer != event.pointer) return;
        _pointer = null;
        _drag?.cancel();
      },
      child: ValueListenableBuilder<bool>(
        valueListenable: _moving,
        child: buildContent(context),
        builder: (_, moving, content) => Stack(
          fit: StackFit.expand,
          children: [
            IgnorePointer(ignoring: moving, child: content),
            if (moving)
              Positioned.fill(
                child: KPullArea(
                  onStart: _startPull,
                  child: const SizedBox.expand(),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final page = _isPage;
    // While it grows the frame around it does the moving.
    final value = _growing ? 1.0 : animation.value;
    final dy = page ? (1 - value) * _windowSize.height : 0.0;
    final radius = math.min(dy, KPanelFeel.pageCornerMax);
    final slide = Stack(
      fit: StackFit.expand,
      children: [
        if (page && value < 1)
          ColoredBox(
            color: const Color(0xFF000000)
                .withValues(alpha: KPanelFeel.pageDimMax * value),
          )
        else
          const SizedBox.shrink(),
        FadeTransition(
          opacity: page ? kAlwaysCompleteAnimation : _boxOpacity,
          child: Transform.translate(
            offset: Offset(0, dy),
            child: ClipRRect(
              borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
              clipBehavior: radius > 0 ? Clip.antiAlias : Clip.none,
              child: child,
            ),
          ),
        ),
      ],
    );
    return _grew ? _grown(animation.value, slide) : slide;
  }

  /// [slide] in the frame that grows it. At rest the frame covers the window
  /// and changes nothing.
  Widget _grown(double value, Widget slide) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.biggest;
      final (:place, :icon) = growsFrom!;
      var top = 0.0, m = 0.0, dim = 0.0;
      if (_growing) {
        final leftAt = _leftAt;
        m = 1 - (leftAt ?? value);
        // What is left of the way down, once the page was left.
        final left = leftAt == null
            ? 1.0
            : leftAt == 0
            ? 0.0
            : value / leftAt;
        top = lerpDouble(size.height, place.top * m, left)!;
        dim = KModalScrim.light * (1 - m) * left;
      }
      return Stack(
        fit: StackFit.expand,
        children: [
          if (_growing)
            ColoredBox(
              color: KModalScrim.of(Theme.of(context).colorScheme, dim),
            )
          else
            const SizedBox.shrink(),
          KMorphFrame(
            size: size,
            place: place,
            top: top,
            m: m,
            full: !_growing,
            icon: icon,
            child: slide,
          ),
        ],
      );
    },
  );
}

/// Counts the time up to the second frame as one frame. The first one builds
/// the page: a page that takes long would else skip the start of its way.
class _FromFirstFrame extends Simulation {
  _FromFirstFrame(this._way);

  static const _oneFrame = 1 / 60;

  final Simulation _way;
  double? _late;

  double _at(double time) {
    if (time <= 0) return 0;
    return time - (_late ??= math.max(0, time - _oneFrame));
  }

  @override
  double x(double time) => _way.x(_at(time));

  @override
  double dx(double time) => _way.dx(_at(time));

  @override
  bool isDone(double time) => _way.isDone(_at(time));
}
