import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/plugins/data/net/fetcher.dart';
import 'package:kanaru/src/plugins/data/net/pinned_http.dart';
import 'package:kanaru/src/plugins/domain/net/net_policy.dart';

import '../../support/async_settle.dart';
import 'net_test_support.dart';

int get _noRouteErrno => Platform.isIOS || Platform.isMacOS ? 51 : 101;

const _fourV4 = [
  fakePublicIp,
  '93.184.216.35',
  '93.184.216.36',
  '93.184.216.37',
];

const _eightV6 = [
  '2606:2800:220:1::1',
  '2606:2800:220:1::2',
  '2606:2800:220:1::3',
  '2606:2800:220:1::4',
  '2606:2800:220:1::5',
  '2606:2800:220:1::6',
  '2606:2800:220:1::7',
  '2606:2800:220:1::8',
];

SocketException _noRouteError() => SocketException(
  'Network is unreachable',
  osError: OSError('Network is unreachable', _noRouteErrno),
);

/// A loopback TCP server that accepts connections and stays silent, so any
/// TLS client connecting to it stalls in `SecureSocket.secure`.
class _SilentTcpServer {
  _SilentTcpServer._(this._server);

  final ServerSocket _server;
  final _sockets = <Socket>[];
  int accepted = 0;
  int bytesReceived = 0;

  int get port => _server.port;

  static Future<_SilentTcpServer> start() async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final silent = _SilentTcpServer._(server);
    server.listen((socket) {
      silent.accepted++;
      silent._sockets.add(socket);
      unawaited(socket.done.then((_) {}, onError: (_) {}));
      socket.listen(
        (chunk) => silent.bytesReceived += chunk.length,
        onError: (_) {},
      );
    });
    return silent;
  }

  Future<void> close() async {
    for (final s in _sockets) {
      s.destroy();
    }
    _sockets.clear();
    await _server.close();
  }
}

/// Returns a [ConnectionTask] that connects to loopback [port] after [delay],
/// simulating a TCP dial delayed by a lost SYN (retransmitted after 1 s).
Future<ConnectionTask<Socket>> _delayedDial(Duration delay, int port) async {
  final completer = Completer<Socket>();
  var cancelled = false;
  unawaited(
    // reuse-ok: test-real-sleep: simulated-latency: simulates a TCP dial delayed past the old equal share (1 s SYN retransmit)
    Future<void>.delayed(delay).then((_) async {
      if (cancelled || completer.isCompleted) return;
      try {
        final socket = await Socket.connect(InternetAddress.loopbackIPv4, port);
        if (cancelled || completer.isCompleted) {
          socket.destroy();
          return;
        }
        completer.complete(socket);
      } on Object catch (e, st) {
        if (!completer.isCompleted) completer.completeError(e, st);
      }
    }),
  );
  return ConnectionTask.fromSocket(completer.future, () {
    cancelled = true;
    if (!completer.isCompleted) {
      completer.completeError(const SocketException('cancelled'));
    }
  });
}

void main() {
  late TestServer tls;

  setUp(() async {
    tls = await TestServer.start(secure: true);
  });

  tearDown(() async {
    await tls.close();
  });

  Uri pub(String path) =>
      Uri.parse('https://repo.example.test:${tls.port}$path');

  Future<void> reply(HttpRequest r, String text) async {
    r.response.write(text);
    await r.response.close();
  }

  HttpFetcher fetcher({
    required HostResolver resolver,
    required SocketDialer dialer,
    Duration connect = const Duration(seconds: 10),
    Duration total = const Duration(seconds: 15),
  }) => HttpFetcher(
    resolver: resolver,
    dialer: dialer,
    context: trustingTestCert(),
    connectLimit: connect,
    totalLimit: total,
  );

  group('dial slice', () {
    test('4 IPv4 and 8 IPv6: slow first IPv4 dial succeeds past the old equal share', () async {
      tls.handler = (r) => reply(r, 'ok');
      final resolver = FakeResolver({
        'repo.example.test': [..._fourV4, ..._eightV6],
      });
      final dialed = <String>[];
      Future<ConnectionTask<Socket>> dial(InternetAddress a, int port) {
        dialed.add(a.address);
        if (a.address == _fourV4.first) {
          return _delayedDial(const Duration(milliseconds: 1200), tls.port);
        }
        if (a.type == InternetAddressType.IPv6) {
          return Future.error(_noRouteError());
        }
        return Future.error(const SocketException('refused'));
      }

      final r = await fetcher(
        resolver: resolver.call,
        dialer: dial,
      ).get(pub('/c.json'), NetPolicy.repo);
      switch (r) {
        case Ok(:final value):
          expect(utf8.decode(value.bytes), 'ok');
        case Err(:final error):
          fail('expected success, got $error');
      }
      expect(dialed, [_fourV4.first]);
    });

    test(
      'IPv6 no-route addresses do not prevent success on a late IPv4 dial',
      () async {
        tls.handler = (r) => reply(r, 'late-v4');
        // IPv6 listed first in the DNS answer; IPv4 is still tried first and
        // its dial slice is not shrunk by the unreachable IPv6 entries.
        final resolver = FakeResolver({
          'repo.example.test': [..._eightV6, ..._fourV4],
        });
        final dialed = <String>[];
        Future<ConnectionTask<Socket>> dial(InternetAddress a, int port) {
          dialed.add(a.address);
          if (a.address == _fourV4[1]) {
            return _delayedDial(const Duration(milliseconds: 1200), tls.port);
          }
          return Future.error(_noRouteError());
        }

        final r = await fetcher(
          resolver: resolver.call,
          dialer: dial,
        ).get(pub('/c.json'), NetPolicy.repo);
        switch (r) {
          case Ok(:final value):
            expect(utf8.decode(value.bytes), 'late-v4');
          case Err(:final error):
            fail('expected success, got $error');
        }
        expect(dialed, [_fourV4[0], _eightV6[0], _fourV4[1]]);
      },
    );

    test(
      'a blackholed first address times out and leaves budget for the next',
      () async {
        tls.handler = (r) => reply(r, 'second');
        final resolver = FakeResolver({
          'repo.example.test': [..._fourV4, ..._eightV6],
        });
        final hanging = HangingDialer();
        final dialed = <String>[];
        Future<ConnectionTask<Socket>> dial(InternetAddress a, int port) {
          dialed.add(a.address);
          if (a.address == _fourV4[0]) {
            return hanging.call(a, port);
          }
          if (a.address == _fourV4[1]) {
            return Socket.startConnect(InternetAddress.loopbackIPv4, tls.port);
          }
          return Future.error(_noRouteError());
        }

        final r = await fetcher(
          resolver: resolver.call,
          dialer: dial,
          connect: const Duration(seconds: 6),
        ).get(pub('/c.json'), NetPolicy.repo);
        switch (r) {
          case Ok(:final value):
            expect(utf8.decode(value.bytes), 'second');
          case Err(:final error):
            fail('expected success, got $error');
        }
        expect(dialed, [_fourV4[0], _eightV6[0], _fourV4[1]]);
        expect(hanging.cancelled, greaterThanOrEqualTo(1));
      },
    );

    test(
      'small connect budget scales the dial floor so later addresses are tried',
      () async {
        final resolver = FakeResolver({
          'repo.example.test': [_fourV4[0], _eightV6[0]],
        });
        final hanging = HangingDialer();
        final dialed = <String>[];
        Future<ConnectionTask<Socket>> dial(InternetAddress a, int port) {
          dialed.add(a.address);
          if (a.type == InternetAddressType.IPv4) {
            return hanging.call(a, port);
          }
          return Future.error(_noRouteError());
        }

        final factory = pinnedConnectionFactory(
          check: (_, _) {},
          resolver: resolver.call,
          dialer: dial,
          context: trustingTestCert(),
          connectTimeout: const Duration(milliseconds: 400),
        );
        final task = await factory(pub('/c.json'), null, null);
        await expectLater(task.socket, throwsA(isA<ConnectTimeout>()));
        expect(dialed, [_fourV4[0], _eightV6[0]]);
        expect(hanging.cancelled, greaterThanOrEqualTo(1));
      },
    );

    test('4 blackholed IPv4 and 1 working IPv6 connects via IPv6 within the budget', () async {
      tls.handler = (r) => reply(r, 'via-v6');
      final resolver = FakeResolver({
        'repo.example.test': [..._fourV4, _eightV6[0]],
      });
      final hanging = HangingDialer();
      final dialed = <String>[];
      Future<ConnectionTask<Socket>> dial(InternetAddress a, int port) {
        dialed.add(a.address);
        if (a.type == InternetAddressType.IPv4) {
          return hanging.call(a, port);
        }
        return Socket.startConnect(InternetAddress.loopbackIPv4, tls.port);
      }

      final clock = Stopwatch()..start();
      final r = await fetcher(
        resolver: resolver.call,
        dialer: dial,
        connect: const Duration(milliseconds: 1000),
      ).get(pub('/c.json'), NetPolicy.repo);
      switch (r) {
        case Ok(:final value):
          expect(utf8.decode(value.bytes), 'via-v6');
        case Err(:final error):
          fail('expected success, got $error');
      }
      expect(dialed, [_fourV4[0], _eightV6[0]]);
      expect(clock.elapsed, lessThan(const Duration(milliseconds: 1000)));
      expect(hanging.cancelled, greaterThanOrEqualTo(1));
    });

    test(
      'a dialer that never returns its task ends as ConnectTimeout within the '
      'budget and cancels a late task',
      () async {
        final resolver = FakeResolver({
          'repo.example.test': [_fourV4[0]],
        });
        final pendingTask = Completer<ConnectionTask<Socket>>();
        final factory = pinnedConnectionFactory(
          check: (_, _) {},
          resolver: resolver.call,
          dialer: (_, _) => pendingTask.future,
          context: trustingTestCert(),
          connectTimeout: const Duration(milliseconds: 200),
        );

        final clock = Stopwatch()..start();
        final task = await factory(pub('/c.json'), null, null);
        await expectLater(task.socket, throwsA(isA<ConnectTimeout>()));
        expect(clock.elapsed, lessThan(const Duration(milliseconds: 600)));

        var lateCancelled = false;
        final lateSocket = Completer<Socket>();
        pendingTask.complete(
          ConnectionTask.fromSocket(lateSocket.future, () {
            lateCancelled = true;
            if (!lateSocket.isCompleted) {
              lateSocket.completeError(const SocketException('cancelled'));
            }
          }),
        );
        await until(() => lateCancelled, what: 'late dialer task to cancel');
      },
      timeout: const Timeout(Duration(seconds: 5)),
    );
  });

  group('TLS handshake bound', () {
    test(
      'a stalled TLS handshake moves on to the next address within the budget',
      () async {
        final silent = await _SilentTcpServer.start();
        addTearDown(silent.close);
        tls.handler = (r) => reply(r, 'second-tls');

        final resolver = FakeResolver({
          'repo.example.test': [_fourV4[0], _fourV4[1]],
        });
        final dialed = <String>[];
        Future<ConnectionTask<Socket>> dial(InternetAddress a, int port) {
          dialed.add(a.address);
          final targetPort = a.address == _fourV4[0] ? silent.port : tls.port;
          return Socket.startConnect(InternetAddress.loopbackIPv4, targetPort);
        }

        final clock = Stopwatch()..start();
        final r = await fetcher(
          resolver: resolver.call,
          dialer: dial,
          connect: const Duration(seconds: 12),
          total: const Duration(seconds: 15),
        ).get(pub('/c.json'), NetPolicy.repo);
        switch (r) {
          case Ok(:final value):
            expect(utf8.decode(value.bytes), 'second-tls');
          case Err(:final error):
            fail('expected success, got $error');
        }
        expect(dialed, [_fourV4[0], _fourV4[1]]);
        expect(silent.accepted, 1);
        expect(silent.bytesReceived, greaterThan(0));
        expect(clock.elapsed, lessThan(const Duration(seconds: 12)));
      },
    );

    test('stalled TLS handshakes on every address end as ConnectTimeout within '
        'connectTimeout', () async {
      final silent = await _SilentTcpServer.start();
      addTearDown(silent.close);

      final resolver = FakeResolver({
        'repo.example.test': [_fourV4[0], _fourV4[1]],
      });
      final dialed = <String>[];
      Future<ConnectionTask<Socket>> dial(InternetAddress a, int port) {
        dialed.add(a.address);
        return Socket.startConnect(InternetAddress.loopbackIPv4, silent.port);
      }

      final factory = pinnedConnectionFactory(
        check: (_, _) {},
        resolver: resolver.call,
        dialer: dial,
        context: trustingTestCert(),
        connectTimeout: const Duration(seconds: 5),
      );

      final clock = Stopwatch()..start();
      final task = await factory(pub('/c.json'), null, null);
      await expectLater(task.socket, throwsA(isA<ConnectTimeout>()));
      expect(clock.elapsed, lessThan(const Duration(seconds: 15)));
      expect(dialed, [_fourV4[0], _fourV4[1]]);
      expect(silent.accepted, 2);
      expect(silent.bytesReceived, greaterThan(0));
    });

    test('an untrusted certificate on the first address is rethrown without '
        'trying the next', () async {
      final resolver = FakeResolver({
        'repo.example.test': [_fourV4[0], _fourV4[1]],
      });
      final dialed = <String>[];
      Future<ConnectionTask<Socket>> dial(InternetAddress a, int port) {
        dialed.add(a.address);
        return Socket.startConnect(InternetAddress.loopbackIPv4, tls.port);
      }

      final factory = pinnedConnectionFactory(
        check: (_, _) {},
        resolver: resolver.call,
        dialer: dial,
        context: SecurityContext(withTrustedRoots: false),
      );

      final task = await factory(pub('/c.json'), null, null);
      await expectLater(task.socket, throwsA(isA<HandshakeException>()));
      expect(dialed, [_fourV4[0]]);
    });
  });
}
