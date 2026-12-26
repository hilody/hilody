import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/format/size_text.dart';

void main() {
  const mib = 1024 * 1024;

  group('a size', () {
    test('whole kilobytes below a megabyte, at least 1', () {
      expect(formatBytes(160 * 1024, 'en'), '160 KB');
      expect(formatBytes(18 * 1024 + 600, 'en'), '19 KB');
      expect(formatBytes(512, 'en'), '1 KB');
      expect(formatBytes(1, 'en'), '1 KB');
      expect(formatBytes(0, 'en'), '0 KB');
    });

    test('one decimal from a megabyte, in the locale of the screen', () {
      expect(formatBytes((4.3 * mib).round(), 'vi'), '4,3 MB');
      expect(formatBytes(5 * mib, 'en'), '5.0 MB');
      expect(formatBytes(1536 * mib, 'en'), '1.5 GB');
    });
  });

  test('kilohertz: one decimal only when not whole', () {
    expect(formatKhz(44100, 'en'), '44.1');
    expect(formatKhz(88200, 'en'), '88.2');
    expect(formatKhz(44100, 'vi'), '44,1');
    expect(formatKhz(48000, 'vi'), '48');
  });

  group('downloaded of a total', () {
    test('megabytes with one decimal in the locale of the screen', () {
      final got = (4.4 * mib).round();
      final total = (10.4 * mib).round();
      expect(downloadedOf(got, total, 'vi'), '4,4 / 10,4 MB');
      expect(downloadedOf(got, total, 'en'), '4.4 / 10.4 MB');
    });

    test('whole kilobytes below a megabyte, never past the total', () {
      expect(downloadedOf(24 * 1024, 38 * 1024, 'en'), '24 / 38 KB');
      expect(downloadedOf(100, 38 * 1024, 'en'), '1 / 38 KB');
      expect(downloadedOf(0, 38 * 1024, 'en'), '0 / 38 KB');
      expect(downloadedOf(99 * 1024, 38 * 1024, 'en'), '38 / 38 KB');
      expect(downloadedOf(0, 18 * 1024 + 500, 'en'), '0 / 18 KB');
    });

    test('without a total only what arrived', () {
      expect(downloadedOf(24 * 1024, null, 'en'), '24 KB');
      expect(downloadedOf(2 * mib, null, 'en'), '2.0 MB');
    });
  });
}
