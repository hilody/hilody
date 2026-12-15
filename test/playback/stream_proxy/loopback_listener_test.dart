import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/data/stream_proxy/loopback_listener.dart';
import 'package:kanaru/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:shelf/shelf.dart';

import '../../online/proxy/support/proxy_rig.dart';
import '../../online/proxy/support/rig_checks.dart';

import '../../support/async_settle.dart';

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
      await until(() => rig.downs == 1 && rig.listener.isUp);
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
    // reuse-ok: test-real-sleep: negative-wait: a rebind after close would need time to happen; nothing positive to wait for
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
    // reuse-ok: test-real-sleep: negative-wait: the server parsing the garbage and (wrongly) going down needs time; nothing positive to wait for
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
      final server = rig.servers.single;
      await until(
        () => server.connectionsInfo().total < 5,
        timeout: const Duration(seconds: 30),
        what: 'the listener to drop connections',
      );
      await Future.wait(closed).timeout(const Duration(seconds: 30));
      for (final s in idle) {
        s.destroy();
      }
      // The sweep is proven above (the idle sockets are gone). It runs on
      // real time and can close a fresh socket before its head is parsed, so
      // it is turned off for the check that the server answers again.
      server.idleTimeout = null;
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

  group('busy cap counts requests in flight, not sockets', () {
    const cap = 3;
    const capped = ProxyLimits(maxConnections: cap);

    Future<int> statusOf(String path, int port) async {
      final s = await Socket.connect(InternetAddress.loopbackIPv4, port);
      try {
        s.write(
          'GET $path HTTP/1.1\r\nHost: 127.0.0.1:$port\r\n'
          'Connection: close\r\n\r\n',
        );
        await s.flush();
        final text = await utf8.decodeStream(s);
        return int.parse(text.split(' ')[1]);
      } finally {
        s.destroy();
      }
    }

    Future<LoopbackListener> startListener(
      Future<Response> Function() h,
    ) async {
      final l = LoopbackListener(
        token: rig.w.token,
        limits: capped,
        handler: (request, target) => h(),
        onDown: () {},
      );
      await l.start();
      return l;
    }

    test('idle sockets over the cap do not refuse a real request', () async {
      rig = await ProxyRig.start();
      final l = await startListener(() async => Response.ok('x'));
      final idle = <Socket>[];
      try {
        for (var i = 0; i < cap + 2; i++) {
          idle.add(await Socket.connect(InternetAddress.loopbackIPv4, l.port!));
        }
        expect(await statusOf(rig.url().path, l.port!), 200);
      } finally {
        for (final s in idle) {
          s.destroy();
        }
        await l.close();
      }
    });

    test('more requests in flight than the cap: 503, then served', () async {
      rig = await ProxyRig.start();
      final release = Completer<void>();
      var entered = 0;
      final l = await startListener(() async {
        entered++;
        await release.future;
        return Response.ok('x');
      });
      try {
        final path = rig.url().path;
        final held = [for (var i = 0; i < cap; i++) statusOf(path, l.port!)];
        await until(() => entered == cap);
        expect(await statusOf(path, l.port!), 503);
        release.complete();
        expect(await Future.wait(held), everyElement(200));
      } finally {
        if (!release.isCompleted) release.complete();
        await l.close();
      }
    });
  });
}
