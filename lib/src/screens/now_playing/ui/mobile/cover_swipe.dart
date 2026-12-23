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
  Timer? _giveUp;

  /// From the release that changes track until the new track is here (or
  /// given up on).
  final ValueNotifier<bool> _pending = ValueNotifier(false);

  /// The drag under the finger is dead until released: it began while a skip
  /// was pending, or the track changed under it.
  bool _ignored = false;
  bool _disposed = false;

  double get offset => _x.value;
  double get distance => (_x.value / _step).clamp(-1.0, 1.0);
  ValueListenable<bool> get pending => _pending;

  @override
  void dispose() {
    _disposed = true;
    _giveUp?.cancel();
    _x.dispose();
    _pending.dispose();
    super.dispose();
  }

  /// A drag on a cover [side] dp wide, a neighbour [step] dp away.
  void start({required double side, required double step}) {
    // Stopping the finish now would leave the cover wherever it is.
    _ignored = _pending.value;
    if (_ignored) return;
    _side = side;
    _step = step;
    _x.stop();
    _finger = _x.value;
  }

  void update(double dx, {required bool hasPrevious, required bool hasNext}) {
    if (_ignored) return;
    _finger += dx;
    final open = _finger < 0 ? hasNext : hasPrevious;
    _x.value = _finger.clamp(-_step, _step) * (open ? 1 : coverSwipeResist);
  }

  /// The release: finishes the slide and then sends the skip, or returns.
  Future<void> end(
    BuildContext context, {
    required double velocity,
    required bool hasPrevious,
    required bool hasNext,
    required VoidCallback onPrevious,
    required VoidCallback onNext,
  }) async {
    if (_ignored) return;
    final fast = velocity.abs() > coverSwipeFlingVelocity;
    final far = _x.value.abs() >= coverSwipeThreshold * _side;
    final sign = fast ? velocity.sign : _x.value.sign;
    final allowed = sign < 0 ? hasNext : hasPrevious;
    if (!((fast || far) && sign != 0 && allowed)) return cancel(context);
    _pending.value = true;
    // A track change from outside stops this, and the future never completes.
    // shortcut: a page disposed during the finish drops the skip; send it from
    // dispose if the page can ever go away that fast.
    await _x.animateTo(
      sign * _step,
      duration: KMotion.fast,
      curve: Curves.easeOut,
    );
    if (_disposed || !context.mounted) return;
    // No new track after a while (the change failed): come back.
    _giveUp = Timer(KMotion.fast + KMotion.slow * 2, () {
      if (_disposed || !context.mounted) return;
      _pending.value = false;
      animateSpringTo(context, _x, 0, KSpring.snappy);
    });
    sign < 0 ? onNext() : onPrevious();
  }

  /// The system took the finger, or the release changes nothing: back to rest.
  Future<void> cancel(BuildContext context) async {
    if (_ignored) return;
    await animateSpringTo(context, _x, 0, KSpring.snappy);
  }

  /// The current track changed: its cover stands at rest at once, where the
  /// neighbour that slid in was.
  void entryChanged() {
    _giveUp?.cancel();
    _ignored = true;
    _x.value = 0;
    _pending.value = false;
  }
}
