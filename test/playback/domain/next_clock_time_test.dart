import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/sleep_timer_state.dart';

void main() {
  DateTime next(DateTime now, int h, int m) => nextClockTime(now, h, m);

  test('a later time today is today, at seconds zero', () {
    expect(
      next(DateTime(2026, 3, 10, 22, 0, 37, 5), 23, 30),
      DateTime(2026, 3, 10, 23, 30),
    );
  });

  test('a time equal to now is tomorrow, a second before it is today', () {
    expect(
      next(DateTime(2026, 3, 10, 23, 30), 23, 30),
      DateTime(2026, 3, 11, 23, 30),
    );
    expect(
      next(DateTime(2026, 3, 10, 23, 29, 59), 23, 30),
      DateTime(2026, 3, 10, 23, 30),
    );
  });

  test('a passed time is tomorrow, over midnight', () {
    expect(
      next(DateTime(2026, 3, 10, 23, 50), 0, 15),
      DateTime(2026, 3, 11, 0, 15),
    );
    expect(next(DateTime(2026, 3, 10, 8), 7, 59), DateTime(2026, 3, 11, 7, 59));
  });

  test('month and year ends roll over', () {
    expect(next(DateTime(2026, 2, 28, 23), 1, 0), DateTime(2026, 3, 1, 1));
    expect(next(DateTime(2026, 12, 31, 23), 1, 0), DateTime(2027, 1, 1, 1));
  });
}
