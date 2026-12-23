import 'dart:async';

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../playback/ui/spring_to_rest.dart';

/// Share of the cover width a drag must pass to change track.
const double coverSwipeThreshold = 0.25;

/// A faster fling than this (40 dp in 250 ms) changes track at any distance.
const double coverSwipeFlingVelocity = 160;

/// How far the cover may be pulled where there is no track to go to.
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
  double _side = 1;
  double _step = 1;

  /// +1 when the cover left to the right (previous), -1 to the left (next).
  double _leftTo = 0;
  Timer? _giveUp;

  /// The drag under the finger began while a skip was pending: it stays dead
  /// until released, even if the skip ends meanwhile.
  bool _ignored = false;
  bool _disposed = false;

  double get offset => _x.value;
  double get distance => _x.value / _step;

  @override
  void dispose() {
    _disposed = true;
    _giveUp?.cancel();
    _x.dispose();
    super.dispose();
  }

  /// A drag on a cover [side] dp wide, a neighbour [step] dp away.
  void start({required double side, required double step}) {
    // Stopping the slide-out now would leave the cover wherever it is.
    _ignored = _leftTo != 0;
    if (_ignored) return;
    _side = side;
    _step = step;
    _x.stop();
  }

  void update(double dx, {required bool hasPrevious, required bool hasNext}) {
    if (_ignored) return;
    var v = _x.value + dx;
    if (v < 0 && !hasNext) v = v.clamp(-coverSwipeResist * _side, 0);
    if (v > 0 && !hasPrevious) v = v.clamp(0, coverSwipeResist * _side);
    _x.value = v;
  }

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
    final commit = (fast || far) && sign != 0 && allowed;
    if (!commit) {
      await animateSpringTo(context, _x, 0, KSpring.snappy);
      return;
    }
    _leftTo = sign;
    // No new track after a while (the change failed): come back.
    _giveUp = Timer(KMotion.fast + KMotion.slow * 2, () {
      if (_disposed || _leftTo == 0 || !context.mounted) return;
      _leftTo = 0;
      animateSpringTo(context, _x, 0, KSpring.snappy);
    });
    sign < 0 ? onNext() : onPrevious();
    await _x.animateTo(
      sign * _step,
      duration: KMotion.fast,
      curve: Curves.easeOut,
    );
  }

  /// The current track changed: after a swipe its cover enters from the
  /// opposite side.
  void entryChanged(BuildContext context) {
    if (_leftTo == 0) return;
    _giveUp?.cancel();
    final from = -_leftTo * _step;
    _leftTo = 0;
    _x.value = from;
    animateSpringTo(context, _x, 0, KSpring.gentle);
  }
}
