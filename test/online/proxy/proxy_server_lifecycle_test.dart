import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';

import 'support/proxy_rig.dart';
import 'support/rig_checks.dart';
import 'support/sniff_bytes.dart';

import '../../support/async_settle.dart';

void main() {
  late ProxyRig rig;
  final logs = RigLogs();
  final body = mp3Stream(10000);

  setUp(logs.start);
  tearDown(() => logs.stopAndCheck(rig));

  group('the engine contract', () {
    setUp(() async => rig = await ProxyRig.start(body: body));

    test('two calls, abandon the first: the GET is still served', () async {
      final u = rig.url();
      final first = Completer<void>();
      final second = Completer<void>();
      expect(await rig.w.open(u, first), isNotNull);
      expect(await rig.w.open(u, second), isNotNull);
      first.complete();
      // reuse-ok: test-real-sleep: setup: lets the first abandon reach the server before the GET
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect((await rig.get(u)).body, body);
    });

    test('both abandoned: 404, the open body ends short, no failure', () async {
      final u = rig.url();
      final a = Completer<void>();
      final b = Completer<void>();
      await rig.w.open(u, a);
      await rig.w.open(u, b);
      rig.w.fixture.stallAfter = 100;
      final pending = rig.get(u);
      await until(() => rig.handler.openBodies == 1);
      // reuse-ok: test-real-sleep: setup: lets the stalled body take its first 100 bytes before the abandon
      await Future<void>.delayed(const Duration(milliseconds: 50));
      a.complete();
      b.complete();
      final answer = await pending;
      expect(answer.cut, isTrue);
      expect(answer.body.length, lessThan(10000));
      expectRefusal(await rig.get(u), 404);
      expect(rig.w.failureOf(u), isNull);
      expect(rig.w.cuts, isEmpty);
      await until(() => rig.handler.openBodies == 0);
    });
  });

  group('drop, update and lock', () {
    setUp(() async {
      rig = await ProxyRig.start(body: body);
      rig.w.fixture
        ..piece = 512
        ..pauseBetweenPieces = const Duration(milliseconds: 25);
    });

    test('a drop cuts that install only and is not offline', () async {
      final other = await rig.w.installAnother();
      final a = await openedUrl(rig);
      final b = rig.url(
        install: other,
        gen: rig.w.watcher.view(other)!.installedAt,
      );
      expect(await rig.w.open(b), isNotNull);
      final fa = rig.get(a);
      final fb = rig.get(b);
      await until(() => rig.handler.openBodies == 2);
      // reuse-ok: test-real-sleep: setup: lets both bodies stream some pieces (25 ms apart) before the install is removed
      await Future<void>.delayed(const Duration(milliseconds: 80));
      await rig.w.remove();
      final (ra, rb) = (await fa, await fb);
      expect(ra.cut, isTrue);
      expect(rb.cut, isFalse);
      expect(rb.body, body);
      final failure = rig.w.failureOf(a);
      expect(failure?.kind, RemoteFailureKind.sourceRemoved);
      expect(failure?.kind, isNot(RemoteFailureKind.offline));
      expect(rig.w.cuts, hasLength(1));
      expect(rig.w.cuts.single.url, rig.w.key(a));
      expect(rig.w.cuts.single.offset, ra.body.length);
      expect(rig.w.cuts.single.failure.kind, RemoteFailureKind.sourceRemoved);
    });

    test('an update in the middle of the body changes nothing', () async {
      final u = await openedUrl(rig);
      final pending = rig.get(u);
      await until(() => rig.handler.openBodies == 1);
      await rig.w.updatePlugin();
      final a = await pending;
      expect(a.cut, isFalse);
      expect(a.body, body);
      expect(rig.w.cuts, isEmpty);
    });

    test(
      'a lock refuses the next GET and cuts a body at its next chunk',
      () async {
        final u = await openedUrl(rig);
        final pending = rig.get(u);
        await until(() => rig.handler.openBodies == 1);
        rig.w.locked = {rig.w.installId};
        final a = await pending;
        expect(a.cut, isTrue);
        expect(rig.w.failureOf(u)?.kind, RemoteFailureKind.proLocked);
        expect(rig.w.cuts.single.failure.kind, RemoteFailureKind.proLocked);
        expect(rig.w.cuts.single.offset, a.body.length);
        expectRefusal(await rig.get(u), 404);
        expect(rig.w.failureOf(u)?.kind, RemoteFailureKind.proLocked);
      },
    );
  });

  group('body limits', () {
    setUp(() async {
      rig = await ProxyRig.start(body: body);
      await openedUrl(rig);
    });

    test('a third GET on one URL ends the oldest body only', () async {
      final u = rig.url();
      final held = rig.w.fixture.holdHead = Completer<void>();
      rig.w.fixture.holdFromIndex = rig.w.fixture.requests.length;
      // Null = the connection broke before even the head went out.
      final one = rig
          .get(u)
          .then<RigAnswer?>((a) => a, onError: (Object _) => null);
      await until(() => rig.handler.openBodies == 1);
      final two = rig.get(u);
      await until(() => rig.handler.openBodies == 2);
      // HEAD needs no body and ends none.
      expect((await rig.get(u, method: 'HEAD')).status, 200);
      expect(rig.handler.openBodies, 2);
      final three = rig.get(u);
      final first = await one;
      expect(first == null || first.cut, isTrue);
      expect(rig.handler.openBodies, 2);
      held.complete();
      for (final answer in [await two, await three]) {
        expect(answer.status, 200);
        expect(answer.cut, isFalse);
        expect(answer.body, body);
      }
      expect(rig.w.failureOf(u), isNull);
      expect(rig.w.cuts, isEmpty);
    });

    test('ending the oldest body does not report an earlier failure', () async {
      final u = rig.url();
      final key = rig.w.key(u);
      rig.w.memory.record(
        key,
        RemoteFailure(
          RemoteFailureKind.busy,
          installId: rig.w.installId,
          sourceName: 'Source',
        ),
        seq: rig.w.playthroughs.lookup(key)!.seq,
      );
      final held = rig.w.fixture.holdHead = Completer<void>();
      rig.w.fixture.holdFromIndex = rig.w.fixture.requests.length;
      final one = rig
          .get(u)
          .then<RigAnswer?>((a) => a, onError: (Object _) => null);
      await until(() => rig.handler.openBodies == 1);
      final two = rig.get(u);
      await until(() => rig.handler.openBodies == 2);
      final three = rig.get(u);
      await one;
      expect(rig.w.cuts, isEmpty);
      expect(rig.w.failureOf(u)?.kind, RemoteFailureKind.busy);
      held.complete();
      await Future.wait([two, three]);
    });

    test('more than six bodies on the server are 503, recorded busy', () async {
      final urls = [
        for (final i in ['a', 'b', 'c', 'd']) await openedUrl(rig, item: i),
      ];
      rig.w.fixture.stallAfter = 100;
      final open = <Future<RigAnswer>>[];
      for (final u in urls.take(3)) {
        open
          ..add(rig.get(u))
          ..add(rig.get(u));
      }
      await until(() => rig.handler.openBodies == 6);
      expectRefusal(await rig.get(urls.last), 503);
      expect(rig.w.failureOf(urls.last)?.kind, RemoteFailureKind.busy);
      expect(rig.w.failureOf(urls.first), isNull);
      rig.w.playthroughs.close();
      await Future.wait(open);
      await until(() => rig.handler.openBodies == 0);
    });
  });

  group('slow clients', () {
    setUp(() async {
      rig = await ProxyRig.start(
        body: mp3Stream(48 << 20),
        limits: const ProxyLimits(
          chunkBytes: 1 << 20,
          markerScan: 1024,
          maxTagBytes: 2048,
          minChunkProgress: 1024,
          gateReuse: Duration.zero,
        ),
      );
    });

    test(
      'a client that stops reading and then closes frees the body',
      () async {
        final u = rig.url();
        expect(await rig.w.open(u), isNotNull);
        final request = await rig.client.getUrl(u);
        final response = await request.close();
        final sub = response.listen((_) {});
        sub.pause();
        // The server fills its socket buffers, then the body is paused.
        await until(() => rig.handler.openBodies == 1);
        // reuse-ok: test-real-sleep: still-true: the paused client's body must still be open after time passes; its deadlines (serverIdle 10 s, stall 15 s in proxy_limits.dart) run on the manual clock, which does not move
        await Future<void>.delayed(const Duration(milliseconds: 800));
        expect(rig.handler.openBodies, 1);
        rig.client.close(force: true);
        await until(
          () => rig.handler.openBodies == 0,
          what: 'the body freed after the client closed',
        );
        expect(rig.handler.openBodies, 0);
        await until(
          () => rig.w.dialer.openSockets == 0,
          what: 'the upstream socket closed',
        );
        expect(rig.w.dialer.openSockets, 0);
        expect(rig.w.failureOf(u), isNull);
        await sub.cancel();
      },
    );
  });
}
