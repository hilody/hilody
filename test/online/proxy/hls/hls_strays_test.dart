import 'package:flutter_test/flutter_test.dart';

import '../../../../integration_test/support/online_hls_strays.dart';

void main() {
  test('the run from the target slot is the new body, the rest strays', () {
    // Seek to slot 60: the new body 60, 61, 62; the old body 12, 13.
    expect(strayFetches([60, 12, 61, 13, 62], 60), [12, 13]);
  });

  test('the old body above the target is a stray too', () {
    expect(strayFetches([60, 300, 61, 301], 60), [300, 301]);
  });

  test('one slot below the target is allowed', () {
    expect(strayFetches([59, 60, 61], 60), isEmpty);
  });

  test('a body that restarts from slot 0 shows as many strays', () {
    final fetched = [60, for (var i = 0; i < 20; i++) i];
    expect(strayFetches(fetched, 60).length, greaterThan(maxStrayFetches));
  });

  test('no fetch at all has no strays', () {
    expect(strayFetches(const [], 60), isEmpty);
  });
}
