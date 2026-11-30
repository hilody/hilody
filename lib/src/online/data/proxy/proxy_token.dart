import 'dart:convert';
import 'dart:math';

/// The proxy's per-run token: 32 random bytes in base64url without padding
/// (43 chars), the first path segment of every proxy URL.
class ProxyToken {
  ProxyToken([Random? random])
    : value = base64Url
          .encode(_bytes(random ?? Random.secure()))
          .replaceAll('=', '');

  final String value;

  late final List<int> _valueBytes = utf8.encode(value);

  /// Whether [given] is the token. Takes the same time wherever the first
  /// difference is, so a guess learns nothing from the timing.
  bool matches(String given) {
    final other = utf8.encode(given);
    var diff = other.length ^ _valueBytes.length;
    for (var i = 0; i < _valueBytes.length; i++) {
      diff |= _valueBytes[i] ^ (i < other.length ? other[i] : 0);
    }
    return diff == 0;
  }

  static List<int> _bytes(Random random) => [
    for (var i = 0; i < 32; i++) random.nextInt(256),
  ];
}
