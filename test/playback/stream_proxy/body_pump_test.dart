import 'dart:async';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';

import '../../support/async_settle.dart';
import '../../online/proxy/support/pump_harness.dart';
import '../../online/proxy/support/rig_checks.dart';
import '../../online/proxy/support/sniff_bytes.dart';

void main() {
  final pr = PumpHarness();

  final logs = RigLogs();

  setUp(logs.start);
  tearDown(() async {
    await pr.close();
    await logs.stopAndCheckToken(pr.w.token.value);
  });

  group('head and digest', () {
    setUp(pr.start);

    test('the first body serves the head from memory, then chunks', () async {
      final u = await pr.opened();
      final h = pr.headOf(u);
      final pump = pr.pumpOf(u);
      final got = await pr.drain(pump);
      expect(got.cut, isFalse);
      expect(got.bytes, pr.body);
      // The probe, then the bytes after the head: the head was not fetched.
      expect(pr.ranges().first, 'bytes=0-4095');
      expect(pr.ranges()[1], startsWith('bytes=$h-'));
      expect(pr.ranges().where((r) => r!.startsWith('bytes=0-')), hasLength(1));
      // The first body that took the whole head freed it.
      expect(pr.w.playthroughs.lookup(pr.w.key(u))!.head, isNull);
    });

    test('after headKeep the head is fetched again and checked', () async {
      final u = await pr.opened();
      final h = pr.headOf(u);
      await until(
        () => pr.w.playthroughs.lookup(pr.w.key(u))!.head == null,
        what: 'the head to be released after headKeep',
      );
      expect(pr.w.playthroughs.lookup(pr.w.key(u))!.head, isNull);
      final got = await pr.drain(pr.pumpOf(u));
      expect(got.bytes, pr.body);
      expect(pr.ranges()[1], 'bytes=0-${h - 1}');
      expect(pr.w.cuts, isEmpty);
    });

    test('a range inside the released head is checked too', () async {
      final u = await pr.opened();
      await until(
        () => pr.w.playthroughs.lookup(pr.w.key(u))!.head == null,
        what: 'the head to be released after headKeep',
      );
      final got = await pr.drain(pr.pumpOf(u, from: 100, end: 199));
      expect(got.bytes, pr.body.sublist(100, 200));
    });

    test('a second body starts from the digest, not from old bytes', () async {
      final u = await pr.opened();
      expect((await pr.drain(pr.pumpOf(u))).bytes, pr.body);
      expect(
        (await pr.drain(pr.pumpOf(u, from: 10, end: 50))).bytes,
        pr.body.sublist(10, 51),
      );
      expect(
        pr.ranges()[pr.ranges().length - 1],
        'bytes=0-${pr.headOf(u) - 1}',
      );
    });

    test(
      'a head that changed upstream is cut and none of it is sent',
      () async {
        final u = await pr.opened();
        await until(
          () => pr.w.playthroughs.lookup(pr.w.key(u))!.head == null,
          what: 'the head to be released after headKeep',
        );
        pr.body[10] ^= 0xFF;
        final got = await pr.drain(pr.pumpOf(u));
        expect(got.cut, isTrue);
        expect(got.bytes, isEmpty);
        pr.expectCut(u, code: 'head-changed', at: 0);
      },
    );
  });

  group('a body that is only a head', () {
    test('is served from memory with no upstream request', () async {
      await pr.start(data: mp3Stream(700));
      final u = await pr.opened();
      expect(pr.headOf(u), 700);
      final before = pr.w.fixture.requests.length;
      final got = await pr.drain(pr.pumpOf(u, from: 10, end: 699));
      expect(got.bytes, pr.body.sublist(10));
      expect(pr.w.fixture.requests.length, before);
      expect(pr.w.cuts, isEmpty);
    });
  });

  group('chunks', () {
    setUp(() => pr.start(data: mp3Stream(20000)));

    test('a multi-chunk body equals the fixture bytes', () async {
      final got = await pr.drain(pr.pumpOf(await pr.opened()));
      expect(sha256.convert(got.bytes), sha256.convert(pr.body));
      expect(pr.ranges().length, greaterThanOrEqualTo(5));
    });

    test('a second chunk of another total is cut at the bytes sent', () async {
      final u = await pr.opened();
      final h = pr.headOf(u);
      final bad = h + 4096;
      pr.w.fixture.claimTotal(2, 99999);
      final got = await pr.drain(pr.pumpOf(u));
      expect(got.cut, isTrue);
      expect(got.bytes, pr.body.sublist(0, bad));
      pr.expectCut(u, code: 'size-changed', at: got.bytes.length);
    });

    test('a 403 on a chunk is http-403', () async {
      final u = await pr.opened();
      // The cached address is asked again once, so both answers are 403.
      // The fresh answer is refused as well: the second 403 ends the track.
      pr.w.fixture
        ..status(2, 403)
        ..status(3, 403)
        ..status(4, 403)
        ..status(5, 403);
      final got = await pr.drain(pr.pumpOf(u));
      expect(got.cut, isTrue);
      pr.expectCut(u, code: 'http-403', at: got.bytes.length);
      expect(pr.w.runner.callsOf(pr.w.installId, 'music.stream'), 2);
    });

    test('a stall is a busy stall', () async {
      await pr.close();
      await pr.start(limits: stallLimits);
      final u = await pr.opened();
      pr.w.fixture.stallAfter = 100;
      final got = await pr.drain(pr.pumpOf(u));
      expect(got.cut, isTrue);
      pr.expectCut(u, code: 'stall', kind: RemoteFailureKind.busy);
      expect(got.bytes.length, greaterThanOrEqualTo(pr.headOf(u)));
      expect(pr.w.cuts.single.offset, got.bytes.length);
    });

    test('tiny ranges are bad-answer after one extra request', () async {
      final u = await pr.opened();
      final before = pr.w.fixture.requests.length;
      pr.w.fixture.tinyRanges = true;
      final got = await pr.drain(pr.pumpOf(u));
      expect(got.cut, isTrue);
      expect(pr.w.fixture.requests.length, lessThanOrEqualTo(before + 1));
      pr.expectCut(u, code: 'bad-answer');
    });

    test('an upstream that answers tiny bodies hits the body budget', () async {
      final u = await pr.opened();
      pr.w.fixture
        ..omitLength = true
        // Less than minChunkProgress per request in many requests: no
        // progress, so the budget is never refilled.
        ..shortBodyBytes = 10;
      final got = await pr.drain(pr.pumpOf(u));
      expect(got.cut, isTrue);
      // The request budget runs out after reconnects: the last transient
      // class is the record, not a bad answer.
      pr.expectCut(u, code: 'stall', at: got.bytes.length);
      expect(got.bytes.length, lessThan(20000));
    });

    test('many seeks on one playthrough all succeed', () async {
      final u = await pr.opened();
      for (var i = 0; i < 15; i++) {
        final from = 1500 + i * 700;
        final got = await pr.drain(pr.pumpOf(u, from: from, end: from + 3000));
        expect(got.cut, isFalse, reason: 'seek $i');
        expect(got.bytes, pr.body.sublist(from, from + 3001));
      }
      expect(pr.w.cuts, isEmpty);
    });

    test('a lock between chunks cuts with proLocked', () async {
      final u = await pr.opened();
      final pump = pr.pumpOf(u);
      final got = <int>[];
      final done = Completer<bool>();
      pump.stream.listen(
        (c) {
          got.addAll(c);
          // While the head is sent, before the first chunk.
          pr.w.locked = {pr.w.installId};
        },
        onError: (Object _) {
          if (!done.isCompleted) done.complete(true);
        },
        onDone: () {
          if (!done.isCompleted) done.complete(false);
        },
      );
      expect(await done.future, isTrue);
      pr.expectCut(u, kind: RemoteFailureKind.proLocked, at: got.length);
    });
  });
}
