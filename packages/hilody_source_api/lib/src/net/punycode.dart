/// Punycode (RFC 3492) encoding of one host label, for internationalised
/// names. Pure Dart; decoding is not needed.
const _base = 36;
const _tMin = 1;
const _tMax = 26;
const _skew = 38;
const _damp = 700;
const _initialBias = 72;
const _initialN = 128;

int _adapt(int delta, int numPoints, bool first) {
  var d = first ? delta ~/ _damp : delta ~/ 2;
  d += d ~/ numPoints;
  var k = 0;
  while (d > ((_base - _tMin) * _tMax) ~/ 2) {
    d ~/= _base - _tMin;
    k += _base;
  }
  return k + (((_base - _tMin + 1) * d) ~/ (d + _skew));
}

String _digit(int d) => String.fromCharCode(d < 26 ? d + 0x61 : d - 26 + 0x30);

/// The ASCII form of [label] without the `xn--` prefix, or null when the
/// label cannot be encoded (surrogate halves, arithmetic overflow).
String? punycodeEncode(String label) {
  final input = label.runes.toList();
  if (input.any((c) => c >= 0xD800 && c <= 0xDFFF)) return null;
  final out = StringBuffer();
  for (final c in input) {
    if (c < 0x80) out.writeCharCode(c);
  }
  final basic = out.length;
  var handled = basic;
  if (basic > 0) out.write('-');
  var n = _initialN;
  var delta = 0;
  var bias = _initialBias;
  while (handled < input.length) {
    var m = 0x7FFFFFFF;
    for (final c in input) {
      if (c >= n && c < m) m = c;
    }
    final step = (m - n) * (handled + 1);
    if (step > 0x7FFFFFFF - delta) return null;
    delta += step;
    n = m;
    for (final c in input) {
      if (c < n) delta++;
      if (c == n) {
        var q = delta;
        for (var k = _base; ; k += _base) {
          final t = k <= bias ? _tMin : (k >= bias + _tMax ? _tMax : k - bias);
          if (q < t) break;
          out.write(_digit(t + (q - t) % (_base - t)));
          q = (q - t) ~/ (_base - t);
        }
        out.write(_digit(q));
        bias = _adapt(delta, handled + 1, handled == basic);
        delta = 0;
        handled++;
      }
    }
    delta++;
    n++;
  }
  return out.toString();
}
