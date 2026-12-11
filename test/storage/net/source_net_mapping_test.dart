import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/storage/data/net/source_net_mapping.dart';
import 'package:kanaru/src/storage/domain/net/source_net_error.dart';

SocketException socket(int? errno) =>
    SocketException('x', osError: errno == null ? null : OSError('x', errno));

void main() {
  group('SourceRetryAfter.parse', () {
    final now = DateTime.utc(2026, 12, 1, 12);

    test('whole seconds', () {
      expect(SourceRetryAfter.parse('7', now), const Duration(seconds: 7));
      expect(SourceRetryAfter.parse(' 120 ', now), const Duration(minutes: 2));
    });

    test('an HTTP date counts from now', () {
      final at = HttpDate.format(now.add(const Duration(seconds: 45)));
      expect(SourceRetryAfter.parse(at, now), const Duration(seconds: 45));
    });

    test('nothing usable gives null', () {
      expect(SourceRetryAfter.parse(null, now), isNull);
      expect(SourceRetryAfter.parse('', now), isNull);
      expect(SourceRetryAfter.parse('0', now), isNull);
      expect(SourceRetryAfter.parse('-5', now), isNull);
      expect(SourceRetryAfter.parse('soon', now), isNull);
      expect(
        SourceRetryAfter.parse(
          HttpDate.format(now.subtract(const Duration(minutes: 1))),
          now,
        ),
        isNull,
      );
    });
  });

  group('sourceNetErrorOf', () {
    SourceNetErrorKind kindOf(Object e, {bool offline = false}) =>
        sourceNetErrorOf(e, offline: offline).kind;

    test('refusals and lookups are unreachable', () {
      expect(kindOf(socket(111)), SourceNetErrorKind.unreachable);
      expect(kindOf(socket(-2)), SourceNetErrorKind.unreachable);
      expect(kindOf(socket(null)), SourceNetErrorKind.unreachable);
      expect(
        kindOf(const HandshakeException('x')),
        SourceNetErrorKind.unreachable,
      );
    });

    test(
      'no network errors are offline, and so is a failure while offline',
      () {
        for (final code in [100, 101, 50, 51]) {
          expect(
            kindOf(socket(code)),
            SourceNetErrorKind.offline,
            reason: '$code',
          );
        }
        expect(kindOf(socket(111), offline: true), SourceNetErrorKind.offline);
      },
    );

    test('timeouts, even when the device is offline', () {
      expect(kindOf(socket(110)), SourceNetErrorKind.timeout);
      expect(kindOf(socket(60)), SourceNetErrorKind.timeout);
      expect(kindOf(socket(110), offline: true), SourceNetErrorKind.timeout);
      expect(
        kindOf(TimeoutException('x', const Duration(seconds: 1))),
        SourceNetErrorKind.timeout,
      );
    });

    test('anything else is a protocol error', () {
      expect(
        kindOf(const HttpException('Invalid header')),
        SourceNetErrorKind.protocol,
      );
      expect(kindOf(const FormatException('x')), SourceNetErrorKind.protocol);
      expect(kindOf(StateError('x')), SourceNetErrorKind.protocol);
    });

    test('an error that is already one passes through', () {
      const error = SourceNetError(
        SourceNetErrorKind.redirectRefused,
        statusCode: 302,
      );
      expect(sourceNetErrorOf(error), same(error));
    });
  });

  group('isDroppedConnection', () {
    test('only a connection closed before an answer', () {
      expect(
        isDroppedConnection(
          const HttpException(
            'Connection closed before full header was received',
          ),
        ),
        isTrue,
      );
      expect(isDroppedConnection(socket(104)), isTrue);
      expect(isDroppedConnection(socket(32)), isTrue);
      expect(isDroppedConnection(socket(54)), isTrue);
      expect(isDroppedConnection(socket(null)), isTrue);
      expect(isDroppedConnection(socket(111)), isFalse);
      expect(isDroppedConnection(socket(110)), isFalse);
      expect(
        isDroppedConnection(const HttpException('Invalid header')),
        isFalse,
      );
      expect(isDroppedConnection(const HandshakeException('x')), isFalse);
      expect(isDroppedConnection(StateError('x')), isFalse);
    });
  });
}
