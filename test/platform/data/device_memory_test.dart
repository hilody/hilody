import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/data/device_memory.dart';

void main() {
  test('reads the total, not the free or swap memory', () {
    expect(
      parseTotalMemoryMb(
        'MemFree:          102400 kB\n'
        'MemTotal:        3798000 kB\n'
        'SwapTotal:       8388608 kB\n',
      ),
      3708,
    );
  });

  test('reads this machine', () {
    expect(readTotalMemoryMb(), greaterThan(256));
  }, skip: !Platform.isLinux);

  test('is unknown when the total is missing', () {
    expect(parseTotalMemoryMb(''), isNull);
    expect(parseTotalMemoryMb('MemTotal: lots\n'), isNull);
  });
}
