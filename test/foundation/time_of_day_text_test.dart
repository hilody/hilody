import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/format/time_of_day_text.dart';

void main() {
  test('morning time is zero padded', () {
    expect(timeOfDayText(DateTime(2026, 11, 30, 9, 5)), '09:05');
  });

  test('evening time stays 24 hour', () {
    expect(timeOfDayText(DateTime(2026, 11, 30, 21, 5)), '21:05');
  });

  test('midnight is 00:00', () {
    expect(timeOfDayText(DateTime(2026, 11, 30)), '00:00');
  });

  test('seconds are dropped', () {
    expect(timeOfDayText(DateTime(2026, 11, 30, 23, 59, 59)), '23:59');
  });
}
