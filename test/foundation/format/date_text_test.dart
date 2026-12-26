import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/format/date_text.dart';

void main() {
  test('day first, two digits each', () {
    final date = DateTime(2025, 6, 8);
    expect(dayText(date), '08/06/2025');
    expect(dayMonthText(date), '08/06');
  });
}
