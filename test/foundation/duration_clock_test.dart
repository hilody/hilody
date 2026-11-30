import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/format/duration_clock.dart';

void main() {
  group('formatClock', () {
    test('zero and negative read 0:00', () {
      expect(formatClock(Duration.zero), '0:00');
      expect(formatClock(const Duration(seconds: -3)), '0:00');
    });

    test('minutes and hours', () {
      expect(formatClock(const Duration(minutes: 4, seconds: 12)), '4:12');
      expect(formatClock(const Duration(minutes: 59, seconds: 59)), '59:59');
      expect(formatClock(const Duration(hours: 1)), '1:00:00');
      expect(
        formatClock(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
      expect(formatClock(const Duration(minutes: 75)), '1:15:00');
      expect(formatClock(const Duration(seconds: 5)), '0:05');
    });

    test('floors by default', () {
      expect(formatClock(const Duration(milliseconds: 59999)), '0:59');
      expect(formatClock(const Duration(milliseconds: 3599999)), '59:59');
    });

    test('roundUp counts a started second', () {
      expect(
        formatClock(const Duration(milliseconds: 59999), roundUp: true),
        '1:00',
      );
      expect(formatClock(const Duration(seconds: 48), roundUp: true), '0:48');
      expect(formatClock(const Duration(seconds: 65), roundUp: true), '1:05');
      expect(
        formatClock(const Duration(milliseconds: 1), roundUp: true),
        '0:01',
      );
      expect(
        formatClock(const Duration(milliseconds: 100), roundUp: true),
        '0:01',
      );
      expect(formatClock(Duration.zero, roundUp: true), '0:00');
    });

    test('roundUp clamps a negative duration to zero', () {
      expect(formatClock(const Duration(seconds: -2), roundUp: true), '0:00');
      expect(
        formatClock(const Duration(milliseconds: -1), roundUp: true),
        '0:00',
      );
    });
  });
}
