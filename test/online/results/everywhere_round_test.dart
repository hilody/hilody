import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/state/results/everywhere_round.dart';

void main() {
  testWidgets('a clock set back does not lengthen the wait', (tester) async {
    var now = DateTime(2026);
    final round = EverywhereRound();
    withClock(Clock(() => now), () {
      round.run(() {});
      now = now.subtract(const Duration(hours: 1));
      round
        ..stop()
        ..run(() {});
    });
    await tester.pump(everywhereWait);
    expect(round.locked, isTrue);
  });
}
