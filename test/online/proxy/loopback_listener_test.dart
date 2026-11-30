import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/proxy_limits.dart';

import 'support/proxy_rig.dart';
import 'support/rig_checks.dart';

void main() {
  late ProxyRig rig;

  final logs = RigLogs();

  setUp(logs.start);
  tearDown(() => logs.stopAndCheck(rig));

  Future<RigAnswer> getOpened() async {
    final u = rig.url();
    expect(await rig.w.open(u), isNotNull);
    return rig.get(u);
  }

  test('two start calls in a row bind once', () async {
    rig = await ProxyRig.start();
    await Future.wait([rig.listener.start(), rig.listener.start()]);
    expect(rig.servers, hasLength(1));
    expect(rig.listener.isUp, isTrue);
    await rig.listener.ready;
  });

  test('the server is on the loopback address', () async {
    rig = await ProxyRig.start();
    expect(rig.servers.single.address, InternetAddress.loopbackIPv4);
    expect(rig.listener.port, rig.servers.single.port);
  });

  test('a failed bind is not kept: the next start binds', () async {
    rig = await ProxyRig.start(failBinds: 1);
    var ready = false;
    unawaited(rig.listener.ready.then((_) => ready = true));
    await expectLater(rig.listener.start(), throwsA(isA<SocketException>()));
    expect(rig.listener.isUp, isFalse);
    expect(ready, isFalse);
    await rig.listener.start();
    expect(rig.listener.isUp, isTrue);
    await rig.listener.ready;
    expect(rig.servers, hasLength(1));
  });

  test(
    'server closed under the listener: down hook, new bind, served',
    () async {
      rig = await ProxyRig.start();
      final first = rig.port;
      await rig.servers.first.close(force: true);
      await rig.until(() => rig.downs == 1 && rig.listener.isUp);
      expect(rig.servers, hasLength(2));
      final fresh = rig.url();
      expect(rig.port, isNotNull, reason: 'bound again (was $first)');
      expect(await rig.w.open(fresh), isNotNull);
      final answer = await rig.get(fresh, range: 'bytes=0-9');
      expect(answer.status, 206);
      expect(answer.body, hasLength(10));
    },
  );

  test('close stops the server and does not rebind', () async {
    rig = await ProxyRig.start();
    await rig.listener.close();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(rig.downs, 0);
    expect(rig.servers, hasLength(1));
    expect(rig.listener.isUp, isFalse);
  });

  test('garbage on a socket does not take the server down', () async {
    rig = await ProxyRig.start();
    final s = await Socket.connect(InternetAddress.loopbackIPv4, rig.port);
    s.add(List.filled(200, 0x80));
    await s.flush();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    s.destroy();
    expect(rig.downs, 0);
    final answer = await getOpened();
    expect(answer.status, 200);
  });

  group('connection cap', () {
    const small = ProxyLimits(
      chunkBytes: 4096,
      readBytes: 1024,
      markerScan: 1024,
      maxTagBytes: 2048,
      minChunkProgress: 100,
      gateReuse: Duration.zero,
      serverIdle: Duration(milliseconds: 200),
    );

    test('100 idle sockets: the next request is served or refused cleanly, '
        'and the idle ones close', () async {
      rig = await ProxyRig.start(limits: small);
      final u = rig.url();
      expect(await rig.w.open(u), isNotNull);
      final idle = <Socket>[];
      final closed = <Future<void>>[];
      for (var i = 0; i < 100; i++) {
        final s = await Socket.connect(InternetAddress.loopbackIPv4, rig.port);
        idle.add(s);
        closed.add(s.drain<void>().then((_) {}, onError: (Object _) {}));
      }
      // Served, refused with 503, or the connection closed by the idle sweep
      // while the flood lasts: all are clean; a hang or a crash is not.
      try {
        final answer = await rig.get(u, range: 'bytes=0-9');
        expect([206, 503], contains(answer.status));
        if (answer.status == 503) expect(answer.body, isEmpty);
      } on HttpException {
        // Closed before the answer.
      }
      // dart:io closes idle sockets within two idle periods; poll the
      // server's own count with a generous bound, whatever the load.
      Future<void> waitFor(bool Function() done) async {
        final end = DateTime.now().add(const Duration(seconds: 30));
        while (!done() && DateTime.now().isBefore(end)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(done(), isTrue, reason: 'condition not reached in 30 s');
      }

      final server = rig.servers.single;
      await waitFor(() => server.connectionsInfo().total < 5);
      await Future.wait(closed).timeout(const Duration(seconds: 30));
      for (final s in idle) {
        s.destroy();
      }
      // With the idle sockets gone the server answers again.
      // A fresh socket: the client's pooled one may be swept as idle.
      final again = await rig.raw(
        u.path,
        host: '127.0.0.1:${rig.port}',
        extra: ['Range: bytes=0-9'],
      );
      expect(again.status, 206);
    });
  });
}
