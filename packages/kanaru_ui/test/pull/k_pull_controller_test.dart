import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

void main() {
  const d = KPanelFeel.commitDistance, v = KPanelFeel.commitFling;
  testWidgets('route simulations scale velocity and stop on first arrival', (
    t,
  ) async {
    final animation = AnimationController(vsync: t);
    addTearDown(animation.dispose);
    const height = 800.0;
    final controller = KPullController(
      animation: animation,
      dpPerStep: (index) {
        expect(index, 0);
        return height;
      },
    );
    for (final target in [0.0, 1.0]) {
      animation.value = target;
      final arrived = controller.simulationTo(target, dpPerSecond: v);
      expect(arrived.isDone(0), isTrue);
      expect(arrived.x(0), target);

      animation.value = .5;
      final speed = target == 0 ? -v : v;
      final motion = controller.simulationTo(target, dpPerSecond: speed);
      expect(motion.dx(0), closeTo(speed / height, 1e-6));
      expect(motion.isDone(0), isFalse);
      for (var ms = 0; ms <= 500; ms++) {
        final seconds = ms / 1000;
        final value = motion.x(seconds);
        expect(value, inInclusiveRange(0, 1));
        if (motion.isDone(seconds)) expect(value, target);
      }
      expect(motion.isDone(.5), isTrue);
    }
  });
  test('a flick beats distance and both respect the range', () {
    for (final sign in [-1, 1]) {
      int snap(double x, double speed, {int origin = 1}) =>
          KPullController.snap(
            origin: origin,
            movedDp: sign * x,
            dpPerSecond: sign * speed,
            min: 0,
            max: 2,
          );
      expect(snap(d - 1, v - 1), 1);
      expect(snap(d + 1, 0), 1 + sign);
      expect(snap(-d - 1, v + 1), 1 + sign);
      expect(snap(0, v, origin: 1 + sign), 1 + sign);
    }
  });
  for (final bounded in [true, false]) {
    testWidgets('settling stops on arrival with speed, bounded $bounded', (
      t,
    ) async {
      final a = bounded
          ? AnimationController(vsync: t)
          : AnimationController.unbounded(vsync: t);
      final c = KPullController(animation: a, dpPerStep: (_) => 600);
      int? target;
      KPullDrag start() => c.dragStart(
        origin: 1,
        limit: 1,
        onRelease: (x, _) {
          target = x;
        },
        onCancel: () {},
      );
      for (final x in [.3, .4]) {
        for (final (distance, result) in [
          (20.0, 1),
          (-20.0, 1),
          (-d - 10, 0),
        ]) {
          a.value = x;
          final drag = start();
          final second = start();
          expect(second.update(20), 0);
          second.end(-v);
          expect(drag.alive, isTrue);
          drag.update(distance);
          drag.end(0);
          expect(target, result);
        }
      }
      a.value = .5;
      final drag = start();
      expect(drag.update(-800), -300);
      final interrupted = c.settle(1);
      expect(drag.alive, isFalse);
      start();
      expect(await interrupted, isNull);
      final speed = c.settle(1, dpPerSecond: v * 4);
      while (!c.settled) {
        await t.pump(const Duration(milliseconds: 16));
        expect(c.value, inInclusiveRange(0, 1));
      }
      expect(c.value, 1);
      expect(await speed, greaterThan(0));
      c.dispose();
      a.dispose();
    });
  }
}
