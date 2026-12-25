import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../playback/ui/spring_to_rest.dart';

/// Share of the cover width a drag must pass to change track.
const double coverSwipeThreshold = 0.25;

/// A faster fling than this (40 dp in 250 ms) changes track at any distance.
const double coverSwipeFlingVelocity = 160;

/// Share of the finger's way the cover goes where there is no track to go to.
const double coverSwipeResist = 0.3;

/// The motion of a sideways swipe on the cover: the drag, the finish, the
/// return, the skip waiting for its track and the timer that gives up on it.
/// [distance] is in covers (-1 next … 1 previous); what draws the swipe listens.
class CoverSwipe extends ChangeNotifier {
  CoverSwipe({required TickerProvider vsync})
    : _x = AnimationController.unbounded(vsync: vsync) {
    _x.addListener(notifyListeners);
  }

  /// The offset in dp.
  final AnimationController _x;

  /// How far the finger went, before the resistance.
  double _finger = 0;
  double _side = 1;
  double _step = 1;

  /// Whether the cover last stood where there is no track to go to.
  bool _resisted = false;

  /// The skip of the slide now running, sent when the slide ends, on the
  /// next touch, or by [_sendTimer] where no frame of the slide is drawn.
  VoidCallback? _skip;
  Timer? _sendTimer;
  Timer? _giveUp;
  BuildContext? _context;

  /// From the release that changes track until the new track is here (or
  /// given up on).
  final ValueNotifier<bool> _pending = ValueNotifier(false);

  bool _dragging = false;

  /// Skips sent whose track change is not here yet: a slow one can land under
  /// a later swipe.
  int _owed = 0;

  /// The drag under the finger began while a skip was pending: the cover
  /// stands where the slide ends until the new track is here, and then
  /// follows the finger.
  bool _waiting = false;

  /// The drag under the finger is dead until released: the track changed
  /// under it, or the change it waited for failed.
  bool _ignored = false;
  bool _disposed = false;

  double get offset => _x.value;
  double get distance => (_x.value / _step).clamp(-1.0, 1.0);
  ValueListenable<bool> get pending => _pending;

  @override
  void dispose() {
    _disposed = true;
    _sendTimer?.cancel();
    _giveUp?.cancel();
    // The page goes during the slide: the swipe still counts. Not from here,
    // where providers cannot change.
    if (_skip case final skip?) scheduleMicrotask(skip);
    _x.dispose();
    _pending.dispose();
    super.dispose();
  }

  /// Sends the skip of a slide still running: a new touch must not lose it.
  void flush() {
    final skip = _skip;
    if (skip == null) return;
    _skip = null;
    _sendTimer?.cancel();
    _awaitTrack();
    skip();
  }

  /// No new track after a while (the change failed): come back.
  void _awaitTrack() {
    _owed++;
    _giveUp?.cancel();
    _giveUp = Timer(KMotion.fast + KMotion.slow * 2, () {
      if (_disposed) return;
      _owed = 0;
      // Two skips can come as one change, the other never does. A later slide
      // still holds its own skip.
      if (!_pending.value || _skip != null) return;
      if (_dragging) _ignored = true;
      _waiting = false;
      _pending.value = false;
      _spring();
    });
  }

  void _spring() {
    final context = _context;
    if (context == null || !context.mounted) return;
    unawaited(animateSpringTo(context, _x, 0, KSpring.snappy));
  }

  /// A drag on a cover [side] dp wide, a neighbour [step] dp away.
  void start({required double side, required double step}) {
    flush();
    _dragging = true;
    _ignored = false;
    _waiting = _pending.value;
    _x.stop();
    if (_waiting) {
      _x.value = _x.value.sign * _step;
      _finger = 0;
    } else {
      _finger = _x.value / (_resisted ? coverSwipeResist : 1);
    }
    _side = side;
    _step = step;
  }

  void update(double dx, {required bool hasPrevious, required bool hasNext}) {
    if (_ignored) return;
    _finger += dx;
    if (_waiting) return;
    _resisted = !(_finger < 0 ? hasNext : hasPrevious);
    _x.value =
        _finger.clamp(-_step, _step) * (_resisted ? coverSwipeResist : 1);
  }

  /// The release: finishes the slide and then sends the skip, or returns.
  void end(
    BuildContext context, {
    required double velocity,
    required bool hasPrevious,
    required bool hasNext,
    required VoidCallback onPrevious,
    required VoidCallback onNext,
  }) {
    if (!_dragging || _ignored) return;
    _context = context;
    final at = _waiting ? _finger : _x.value;
    final fast = velocity.abs() > coverSwipeFlingVelocity;
    // A fling back against the side the cover is on takes the change back.
    if (fast && at != 0 && velocity.sign != at.sign) return cancel(context);
    final far = at.abs() >= coverSwipeThreshold * _side;
    final sign = fast ? velocity.sign : at.sign;
    // While waiting, what is known of the neighbours is the old song's.
    final allowed = _waiting || (sign < 0 ? hasNext : hasPrevious);
    if (!((fast || far) && sign != 0 && allowed)) return cancel(context);
    _dragging = false;
    final skip = sign < 0 ? onNext : onPrevious;
    if (_waiting) {
      _waiting = false;
      _awaitTrack();
      return skip();
    }
    _pending.value = true;
    _skip = skip;
    // A page that is covered draws no more frames of the slide.
    _sendTimer = Timer(KMotion.fast * 2, flush);
    // Never completes when another motion takes over, which has sent or
    // dropped the skip by then.
    unawaited(
      _x
          .animateTo(
            sign * _step,
            duration: KMotion.duration(context, KMotion.fast),
            curve: Curves.easeOut,
          )
          .then((_) => _disposed ? null : flush()),
    );
  }

  /// The system took the finger, or the release changes nothing: back to rest.
  void cancel(BuildContext context) {
    if (!_dragging || _ignored) return;
    _dragging = false;
    _context = context;
    // The slide it waits for stays where it is.
    if (_waiting) {
      _waiting = false;
      return;
    }
    _spring();
  }

  /// The current track changed: its cover stands at rest at once, where the
  /// neighbour that slid in was.
  void entryChanged() {
    // The change of an earlier swipe leaves what the finger did since.
    final earlier = _owed > 0;
    if (earlier) _owed--;
    if (_owed == 0) _giveUp?.cancel();
    // Its slide runs on and then sends its own skip.
    if (earlier && _skip != null) return;
    _skip = null;
    _sendTimer?.cancel();
    if (_waiting || (earlier && _dragging)) {
      // The drag that hurried the skip moves the new cover.
      _waiting = false;
      _resisted = false;
      _x.value = _finger.clamp(-_step, _step);
    } else {
      _ignored = _dragging;
      _x.value = 0;
    }
    _pending.value = false;
  }
}
