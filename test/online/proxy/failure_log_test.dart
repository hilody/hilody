import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/failure_log.dart';
import 'package:kanaru/src/playback/data/stream_proxy/proxy_refusal.dart';
import 'package:kanaru/src/online/data/proxy/remote_failure_map.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/playback/domain/playback_notice.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';

import '../../playback/support/manual_open_clock.dart';

const id = 'inst';

RemoteFailure http(int status) => trackFailure(
  id,
  'Source',
  status == 404 || status == 410
      ? RemoteFailureCause.gone
      : RemoteFailureCause.other,
  codeHttp(status),
);

void main() {
  late ManualOpenClock clock;
  late List<(String, String, String)> lines;
  late ProxyFailureLog log;

  setUp(() {
    clock = ManualOpenClock();
    lines = [];
    log = ProxyFailureLog(
      clock: clock,
      write: (i, k, m) => lines.add((i, k, m)),
    );
  });

  test('three identical failures are written once', () {
    for (var i = 0; i < 3; i++) {
      log.note('u', http(403), host: 'cdn.example.test');
    }
    expect(lines, [(id, 'server', 'proxy http-403 (cdn.example.test)')]);
  });

  test('fail, serve, fail, serve, fail is written once', () {
    for (var i = 0; i < 3; i++) {
      log.note('u', http(403), host: 'a.test');
      clock.advance(const Duration(seconds: 10));
    }
    expect(lines, hasLength(1));
  });

  test('alternating A and B writes at most three lines', () {
    for (var i = 0; i < 10; i++) {
      log.note('u', http(i.isEven ? 403 : 500), host: 'a.test');
      log.note('u', http(403), host: 'b.test');
    }
    expect(lines, hasLength(3));
  });

  test('the same code on another host is another line', () {
    log.note('u', http(403), host: 'a.test');
    log.note('u', http(403), host: 'b.test');
    expect(lines, hasLength(2));
  });

  test('another URL has its own window', () {
    log.note('u1', http(403), host: 'a.test');
    log.note('u2', http(403), host: 'a.test');
    expect(lines, hasLength(2));
  });

  test('the window expires and the pair is written again', () {
    log.note('u', http(403), host: 'a.test');
    clock.advance(failureTtl - const Duration(seconds: 1));
    log.note('u', http(403), host: 'a.test');
    expect(lines, hasLength(1));
    clock.advance(const Duration(seconds: 2));
    log.note('u', http(403), host: 'a.test');
    expect(lines, hasLength(2));
  });

  test('a throwing write does not throw out of note', () {
    final bad = ProxyFailureLog(
      clock: clock,
      write: (_, _, _) => throw StateError('boom'),
    );
    expect(() => bad.note('u', http(403)), returnsNormally);
  });

  test('no host: the message holds the code only', () {
    log.note('u', http(403));
    expect(lines.single.$3, 'proxy http-403');
  });

  test('no code writes no line', () {
    log.note('u', plainFailure(RemoteFailureKind.busy, id, 'S'));
    expect(lines, isEmpty);
  });

  test('a failure of a plugin call is never written', () {
    final f = failureOfOnline(
      const OnlineFailure(OnlineFailureKind.gone),
      installId: id,
      sourceName: 'S',
      now: clock.now(),
    );
    expect(isScriptFailure(f), isTrue);
    log.note('u', f, host: 'a.test');
    // Re-announced the way a closed body does: the same instance.
    log.note('u', f, host: 'a.test');
    expect(lines, isEmpty);
  });

  test('a proxy-made failure with the same fields is not marked', () {
    final script = failureOfOnline(
      const OnlineFailure(OnlineFailureKind.gone),
      installId: id,
      sourceName: 'S',
      now: clock.now(),
    );
    final proxy = trackFailure(id, 'S', RemoteFailureCause.gone);
    expect(proxy.kind, script.kind);
    expect(isScriptFailure(proxy), isFalse);
  });

  test('a removed source and a locked stream write nothing', () {
    log.note('u', plainFailure(RemoteFailureKind.sourceRemoved, id, 'S', 'x'));
    log.note('u', plainFailure(RemoteFailureKind.proLocked, id, 'S', 'x'));
    expect(lines, isEmpty);
  });

  test('the URL cap drops the oldest URL', () {
    for (var i = 0; i < failureCap + 1; i++) {
      log.note('u$i', http(403), host: 'a.test');
    }
    expect(lines, hasLength(failureCap + 1));
    // u0 was dropped, so it is written again; the newest still is held.
    log.note('u0', http(403), host: 'a.test');
    expect(lines, hasLength(failureCap + 2));
    log.note('u$failureCap', http(403), host: 'a.test');
    expect(lines, hasLength(failureCap + 2));
  });

  group('kinds', () {
    RemoteFailure plain(RemoteFailureKind k, [String? code]) =>
        plainFailure(k, id, 'S', code);

    final rows = <(String, RemoteFailure, String)>[
      ('offline', plain(RemoteFailureKind.offline), 'network'),
      (
        'unreachable',
        plain(RemoteFailureKind.offline, codeUnreachable),
        'network',
      ),
      ('stall', plain(RemoteFailureKind.busy, codeStall), 'timeout'),
      ('timeout', plain(RemoteFailureKind.busy, codeTimeout), 'timeout'),
      ('rate limit', plain(RemoteFailureKind.rateLimited), 'rateLimited'),
      ('404', http(404), 'unavailable'),
      ('410', http(410), 'unavailable'),
      (
        'gone',
        trackFailure(id, 'S', RemoteFailureCause.gone, 'x'),
        'unavailable',
      ),
      ('403', http(403), 'server'),
      ('500', http(500), 'server'),
      (
        'bad answer',
        trackFailure(id, 'S', RemoteFailureCause.other, codeBadAnswer),
        'invalidResponse',
      ),
      (
        'size changed',
        trackFailure(id, 'S', RemoteFailureCause.other, codeSizeChanged),
        'invalidResponse',
      ),
      (
        'range ignored',
        trackFailure(id, 'S', RemoteFailureCause.other, codeRangeIgnored),
        'invalidResponse',
      ),
      (
        'head changed',
        trackFailure(id, 'S', RemoteFailureCause.other, codeHeadChanged),
        'invalidResponse',
      ),
      (
        'link refused',
        trackFailure(
          id,
          'S',
          RemoteFailureCause.linkRefused,
          codeRedirectBlocked,
        ),
        'invalidResponse',
      ),
    ];
    for (final (name, failure, kind) in rows) {
      test('$name is $kind', () {
        log.note('u', failure, host: 'a.test');
        expect(lines.single.$2, kind);
      });
    }
  });
}
