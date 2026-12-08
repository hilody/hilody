import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../tokens/k_motion.dart';
import 'k_back_swipe_recognizer.dart';

enum _Phase {
  /// No drag, or one that was dropped; the finger (if any) is ignored.
  idle,

  /// The finger holds the page.
  dragging,

  /// Released toward leaving, the pop was refused or is not settled yet.
  deciding,

  /// The page animates to rest or out; the gesture stays open until it ends.
  settling,
}

/// The drag of one sub-page route: owns the recogniser, moves the route's
/// animation controller with the finger and decides at release whether the
/// page leaves.
///
/// The navigator is told about the gesture (`didStartUserGesture`) when the
/// drag is accepted and `didStopUserGesture` exactly once afterwards: when the
/// page is at rest or gone, never earlier, so the transition keeps its linear
/// mapping until then. A missed stop would leave the navigator ignoring every
/// touch. Routes are popped, replaced or hidden by code that runs in the build
/// phase, where the navigator must not be notified: those changes only
/// schedule a check after the frame.
///
/// Lives as long as the route, so the drag survives the transition around the
/// page being swapped (slide, fade, none), rotation and motion changes.
class KBackSwipeDrag extends ChangeNotifier {
  KBackSwipeDrag({
    required this.route,
    required this.controller,
    required this.isInstant,
  }) {
    recognizer
      ..onStart = _onStart
      ..onUpdate = _onUpdate
      ..onEnd = _onEnd;
  }

  final PageRoute<void> route;

  /// The route's transition controller (protected on the route itself).
  final AnimationController? Function() controller;

  /// Animations are off right now: settling takes no time.
  final bool Function() isInstant;

  final KBackSwipeRecognizer recognizer = KBackSwipeRecognizer();

  _Phase _phase = _Phase.idle;
  NavigatorState? _navigator;

  /// The distance the page slide covers, so the page edge stays under the
  /// finger. Kept current by the zone as the layout changes (rotation).
  double travel = 0;
  bool Function()? _canSwipe;
  bool _hidden = false;
  bool _disposed = false;

  /// A gesture is open on the navigator: the page maps linearly to the finger
  /// until it is at rest or gone.
  bool get held => _navigator != null;

  Duration get _settleDuration =>
      isInstant() ? Duration.zero : KMotion.backSwipeSettle;

  /// Offers a pointer that went down in the swipe zone.
  void offer(
    PointerDownEvent event, {
    required DeviceGestureSettings? gestureSettings,
    bool Function()? canSwipe,
  }) {
    if (_phase != _Phase.idle || travel <= 0) return;
    if (!route.popGestureEnabled || !_allows(canSwipe)) return;
    recognizer.gestureSettings = gestureSettings;
    _canSwipe = canSwipe;
    recognizer.addPointer(event);
  }

  /// The tab holding the page was hidden. Popping a hidden page would edit the
  /// visible tab's stack, so the page returns to rest instead.
  void hide() {
    if (_navigator == null) return;
    _hidden = true;
    _afterFrame(_returnToRest);
  }

  void _onStart(DragStartDetails details) {
    final nav = route.navigator;
    if (_phase != _Phase.idle || nav == null) return;
    if (!route.popGestureEnabled || !_allows(_canSwipe)) return;
    _navigator = nav;
    _phase = _Phase.dragging;
    _hidden = false;
    nav.didStartUserGesture();
    _notify();
  }

  void _onUpdate(DragUpdateDetails details) {
    if (_phase != _Phase.dragging) return;
    final c = controller();
    if (c == null) return;
    // A drag that began on the shell's cutout strip never passed the
    // navigator's pointer listener, so nothing cancels it when the page is
    // popped, replaced or covered: the finger stops steering here.
    if (!route.isActive) {
      _phase = _Phase.settling;
      return _stopWhenSettled();
    }
    if (!route.isCurrent) return _settleBack();
    c.value -= (details.primaryDelta ?? 0) / travel;
  }

  void _onEnd(DragEndDetails details) {
    if (_phase != _Phase.dragging) return;
    final velocity = (details.primaryVelocity ?? 0) / travel;
    final c = controller();
    if (c == null || !route.isActive) {
      _phase = _Phase.settling;
      _stopWhenSettled();
    } else if (!route.isCurrent || recognizer.endedByCancel || !_mayLeave()) {
      _settleBack();
    } else if (velocity.abs() >= 1 ? velocity > 0 : c.value < 0.5) {
      _leave();
    } else {
      _settleBack();
    }
  }

  /// Back still does what a swipe would do (it can change during the drag).
  bool _mayLeave() =>
      route.isCurrent &&
      !route.isFirst &&
      !route.willHandlePopInternally &&
      route.popDisposition != RoutePopDisposition.doNotPop &&
      _allows(_canSwipe);

  /// The shell's answer. An error in it is reported as the framework reports
  /// one in a callback and counts as "no": the gesture then settles back
  /// instead of staying open on a page that cannot be left.
  bool _allows(bool Function()? canSwipe) {
    if (canSwipe == null) return true;
    try {
      return canSwipe();
    } on Object catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'kanaru_ui back swipe',
          context: ErrorDescription('while asking if the page may be left'),
        ),
      );
      return false;
    }
  }

  void _leave() {
    _phase = _Phase.deciding;
    _navigator!.pop();
    if (route.isActive) {
      // Refused, or removed a moment later (a page with an exit guard answers
      // after the frame): hold the page and look again then.
      _afterFrame(_decide);
    } else {
      _settleOut();
    }
  }

  void _decide() {
    if (_phase != _Phase.deciding) return;
    if (_disposed) {
      _stop();
    } else if (route.isActive) {
      _settleBack();
    } else {
      _settleOut();
    }
  }

  void _settleBack() {
    _phase = _Phase.settling;
    final c = controller();
    if (c == null || _disposed) return _stop();
    unawaited(
      c.animateTo(
        1,
        duration: _settleDuration,
        curve: KMotion.backSwipeSettleCurve,
      ),
    );
    _stopWhenSettled();
  }

  void _settleOut() {
    _phase = _Phase.settling;
    final c = controller();
    // The pop can already be over (a zero-length transition).
    if (c != null && !_disposed && c.isAnimating) {
      unawaited(
        c.animateBack(
          0,
          duration: _settleDuration,
          curve: KMotion.backSwipeSettleCurve,
        ),
      );
    }
    _stopWhenSettled();
  }

  /// Closes the gesture when the controller reaches an end (now, if it is not
  /// running). Until then the transition keeps its linear mapping.
  void _stopWhenSettled() {
    final c = controller();
    if (c == null || _disposed || !c.isAnimating) return _stop();
    late AnimationStatusListener listener;
    listener = (status) {
      if (status != AnimationStatus.completed &&
          status != AnimationStatus.dismissed) {
        return;
      }
      c.removeStatusListener(listener);
      _stop();
    };
    c.addStatusListener(listener);
  }

  /// After the frame in which the tab was hidden. A page pushed over this one
  /// cancels the pointer, which the release handles; a hidden page is the one
  /// case with no pointer event.
  void _returnToRest() {
    if (_navigator == null || !_hidden) return;
    if (_disposed) return _stop();
    if (!route.isActive) return; // leaving: the gesture closes with the route
    _phase = _Phase.idle;
    controller()?.value = 1;
    _stop();
  }

  void _stop() {
    _phase = _Phase.idle;
    _hidden = false;
    final nav = _navigator;
    if (nav == null) return;
    _navigator = null;
    _notify();
    if (nav.mounted) nav.didStopUserGesture();
  }

  void _afterFrame(VoidCallback action) {
    SchedulerBinding.instance
      ..addPostFrameCallback((_) => action())
      ..ensureVisualUpdate();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    recognizer.dispose();
    // The route can go while the gesture is open, in the build phase: close it
    // after the frame.
    if (_navigator != null) _afterFrame(_stop);
    super.dispose();
  }
}
