import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_token.dart';

void main() {
  test('43 base64url characters without padding', () {
    final token = ProxyToken();
    expect(token.value.length, 43);
    expect(token.value, matches(RegExp(r'^[A-Za-z0-9_-]{43}$')));
  });

  test('two tokens differ', () {
    expect(ProxyToken().value, isNot(ProxyToken().value));
  });

  test('matches only the exact token', () {
    final token = ProxyToken(Random(1));
    expect(token.matches(token.value), isTrue);
    expect(token.matches(''), isFalse);
    expect(token.matches(token.value.substring(1)), isFalse);
    expect(token.matches('${token.value}x'), isFalse);
    final flipped =
        '${token.value.substring(0, 42)}${token.value[42] == 'A' ? 'B' : 'A'}';
    expect(token.matches(flipped), isFalse);
  });
}
