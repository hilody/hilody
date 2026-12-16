import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_refusal.dart';
import 'package:hilody/src/online/data/proxy/remote_failure_map.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';

final _now = DateTime.utc(2026, 11, 29, 12);
const _id = 'plugin-0123456789abcdef0123456789abcdef';

RemoteFailure _status(int s, {String? retryAfter}) => failureOfStatus(
  s,
  installId: _id,
  sourceName: 'Src',
  now: _now,
  retryAfter: retryAfter,
);

RemoteFailure _refusal(ProxyRefusal r) =>
    failureOfRefusal(r, installId: _id, sourceName: 'Src');

void expectFailure(
  RemoteFailure f,
  RemoteFailureKind kind, {
  RemoteFailureCause? cause,
  String? code,
}) {
  expect(f.kind, kind);
  expect(f.cause, cause);
  expect(f.code, code);
  expect(f.installId, _id);
  expect(f.sourceName, 'Src');
}

void main() {
  group('status', () {
    test('404 and 410 are gone', () {
      for (final s in [404, 410]) {
        expectFailure(
          _status(s),
          RemoteFailureKind.track,
          cause: RemoteFailureCause.gone,
          code: 'http-$s',
        );
      }
    });

    test('403, other 4xx and 5xx are other', () {
      for (final s in [400, 403, 416, 500, 503]) {
        expectFailure(
          _status(s),
          RemoteFailureKind.track,
          cause: RemoteFailureCause.other,
          code: 'http-$s',
        );
      }
    });

    test('429 reads Retry-After, else 60 s', () {
      final a = _status(429, retryAfter: '120');
      expect(a.kind, RemoteFailureKind.rateLimited);
      expect(a.pauseLength, const Duration(seconds: 120));
      expect(a.until, _now.add(const Duration(seconds: 120)));
      expect(_status(429).pauseLength, const Duration(seconds: 60));
    });

    test('a status below 400 is a bad answer', () {
      expectFailure(
        _status(200),
        RemoteFailureKind.track,
        cause: RemoteFailureCause.other,
        code: 'bad-answer',
      );
    });
  });

  group('refusals', () {
    test('every refusal', () {
      final table = {
        ProxyRefusal.formatUnsupported: (
          RemoteFailureKind.track,
          RemoteFailureCause.formatUnsupported,
          'format-unsupported',
        ),
        ProxyRefusal.blockedHost: (
          RemoteFailureKind.track,
          RemoteFailureCause.linkRefused,
          'blocked-host',
        ),
        ProxyRefusal.redirectBlocked: (
          RemoteFailureKind.track,
          RemoteFailureCause.linkRefused,
          'redirect-blocked',
        ),
        ProxyRefusal.badAnswer: (
          RemoteFailureKind.track,
          RemoteFailureCause.other,
          'bad-answer',
        ),
        ProxyRefusal.stall: (RemoteFailureKind.busy, null, 'stall'),
        ProxyRefusal.sizeChanged: (
          RemoteFailureKind.track,
          RemoteFailureCause.other,
          'size-changed',
        ),
        ProxyRefusal.rangeIgnored: (
          RemoteFailureKind.track,
          RemoteFailureCause.other,
          'range-ignored',
        ),
        ProxyRefusal.headChanged: (
          RemoteFailureKind.track,
          RemoteFailureCause.other,
          'head-changed',
        ),
        ProxyRefusal.timeout: (RemoteFailureKind.busy, null, 'timeout'),
        ProxyRefusal.gateUnavailable: (RemoteFailureKind.busy, null, null),
        ProxyRefusal.serverDown: (RemoteFailureKind.busy, null, null),
        ProxyRefusal.sourceRemoved: (
          RemoteFailureKind.sourceRemoved,
          null,
          null,
        ),
        ProxyRefusal.proLocked: (RemoteFailureKind.proLocked, null, null),
      };
      expect(table.keys.toSet(), ProxyRefusal.values.toSet());
      table.forEach((r, row) {
        expectFailure(_refusal(r), row.$1, cause: row.$2, code: row.$3);
      });
    });
  });
}
