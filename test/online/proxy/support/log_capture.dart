import 'package:flutter_test/flutter_test.dart';

/// Fails when any of [lines] holds a token, a host or a header value.
void expectNoSecrets(
  Iterable<String> lines, {
  Iterable<String> tokens = const [],
  Iterable<String> hosts = const [],
  Iterable<String> headerValues = const [],
}) {
  final secrets = [...tokens, ...hosts, ...headerValues];
  for (final line in lines) {
    for (final secret in secrets) {
      expect(
        line.contains(secret),
        isFalse,
        reason: 'a log line holds a secret',
      );
    }
  }
}
