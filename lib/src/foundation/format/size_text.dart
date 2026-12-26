import 'dart:math' as math;

import 'package:intl/intl.dart' show NumberFormat;

const _mib = 1024 * 1024;
const _gib = 1024 * _mib;

/// Whole kilobytes; anything that exists is at least 1.
int _kib(int bytes) => bytes > 0 ? math.max(1, (bytes / 1024).round()) : 0;

/// A file or package size, binary units: `163 KB`, `4.3 MB`, `1.5 GB`.
String formatBytes(int bytes, String locale) {
  if (bytes < _mib) return '${_kib(bytes)} KB';
  final decimal = NumberFormat('0.0', locale);
  return bytes < _gib
      ? '${decimal.format(bytes / _mib)} MB'
      : '${decimal.format(bytes / _gib)} GB';
}

/// `4.4 / 10.4 MB` or `24 / 38 KB`: the unit follows the total and is written
/// once. Without a total only the received part is written.
String downloadedOf(int received, int? total, String locale) {
  final whole = total != null && total > 0 ? total : null;
  final got = whole == null ? received : math.min(received, whole);
  final mb = (whole ?? got) >= _mib;
  final decimal = NumberFormat('0.0', locale);
  String number(int bytes) {
    if (mb) return decimal.format(bytes / _mib);
    return '${_kib(bytes)}';
  }

  final amount = whole == null
      ? number(got)
      : '${number(got)} / ${number(whole)}';
  return '$amount ${mb ? 'MB' : 'KB'}';
}

/// `44.1` for 44100 Hz, `48` for 48000.
String formatKhz(int hz, String locale) {
  final k = hz / 1000;
  return k == k.roundToDouble()
      ? '${k.round()}'
      : NumberFormat('0.0', locale).format(k);
}
