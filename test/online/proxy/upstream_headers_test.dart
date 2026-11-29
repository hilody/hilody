import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/upstream_headers.dart';

void main() {
  group('parseContentRange', () {
    test('reads start, end and total', () {
      expect(parseContentRange('bytes 0-99/1000'), (
        start: 0,
        end: 99,
        total: 1000,
      ));
      expect(parseContentRange('bytes 5-9/*'), (start: 5, end: 9, total: null));
    });

    test('refuses other shapes and ends out of order', () {
      for (final value in [
        null,
        'bytes 9-5/100',
        'bytes 0-100/100',
        'bytes */100',
        'items 0-1/2',
        'bytes 0-1/1234567890123456',
      ]) {
        expect(parseContentRange(value), isNull, reason: '$value');
      }
    });
  });

  group('unsatisfiedRangeTotal', () {
    test('the total of an unsatisfied range', () {
      expect(unsatisfiedRangeTotal('bytes */1234'), 1234);
      expect(unsatisfiedRangeTotal('bytes 0-1/2'), isNull);
      expect(unsatisfiedRangeTotal(null), isNull);
    });
  });
}
