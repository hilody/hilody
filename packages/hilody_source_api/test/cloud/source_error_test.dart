import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_source_api/hilody_source_api.dart';

void main() {
  test('network errors preserve retry metadata and fold refused redirects into protocol', () {
    const kinds = {
      SourceNetErrorKind.unreachable: SourceErrorKind.unreachable,
      SourceNetErrorKind.offline: SourceErrorKind.offline,
      SourceNetErrorKind.timeout: SourceErrorKind.timeout,
      SourceNetErrorKind.protocol: SourceErrorKind.protocol,
      SourceNetErrorKind.redirectRefused: SourceErrorKind.protocol,
      SourceNetErrorKind.cancelled: SourceErrorKind.cancelled,
      SourceNetErrorKind.rateLimited: SourceErrorKind.rateLimited,
    };
    for (final kind in SourceNetErrorKind.values) {
      expect(SourceError.fromNetwork(SourceNetError(kind)).kind, kinds[kind]);
    }
    final error = SourceError.fromNetwork(
      const SourceNetError(
        SourceNetErrorKind.rateLimited,
        statusCode: 503,
        retryAfter: Duration(seconds: 31),
      ),
    );
    expect(error.statusCode, 503);
    expect(error.retryAfter, const Duration(seconds: 31));
  });

  test('HTTP errors distinguish credentials, missing files and throttling', () {
    for (final code in [401, 403]) {
      expect(SourceError.fromStatus(code).kind, SourceErrorKind.authFailed);
    }
    expect(SourceError.fromStatus(404).kind, SourceErrorKind.notFound);
    expect(SourceError.fromStatus(500).kind, SourceErrorKind.protocol);
    for (final code in [429, 503]) {
      final error = SourceError.fromStatus(
        code,
        retryAfter: const Duration(minutes: 1),
      );
      expect(error.kind, SourceErrorKind.rateLimited);
      expect(error.statusCode, code);
      expect(error.retryAfter, const Duration(minutes: 1));
    }
  });

  test('a closed keyring is only an unreachable account', () {
    SourceError closed(SourceErrorKind kind) =>
        SourceError(kind, loginStoreUnavailable: true);
    expect(closed(SourceErrorKind.unreachable).loginStoreUnavailable, isTrue);
    expect(
      () => closed(SourceErrorKind.authFailed),
      throwsA(isA<AssertionError>()),
    );
  });
}
