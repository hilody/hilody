import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/playthroughs.dart';
import 'package:kanaru/src/playback/data/stream_proxy/proxy_refusal.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';

import '../../support/async_settle.dart';
import 'support/prepare_support.dart';
import 'support/proxy_world.dart';

void main() {
  late ProxyWorld w;

  setUp(() async => w = await ProxyWorld.start());
  tearDown(() => w.close());

  Future<void> settled(String key) =>
      until(() => w.playthroughs.lookup(key)?.opened.isCompleted ?? true);

  test('prepare warms a non-urgent stream that is never served', () async {
    final u = w.url();
    final key = w.key(u);
    await w.prepare(u);
    await settled(key);
    expect(w.runner.calls, hasLength(1));
    expect(w.runner.calls.single.urgent, isFalse);
    expect(w.fixture.requests, isNotEmpty);
    final p = w.playthroughs.lookup(key)!;
    expect(p.prepared, isTrue);
    expect(p.keepTimer?.isActive, isTrue);
    expect(w.memory.heldCount, 0);
    expect(await w.playthroughs.servableNow(key), isFalse);
    // The engine adopts it: no new run, the keep timer is gone.
    expect((await w.open(u))?.format, 'mp3');
    expect(w.runner.calls, hasLength(1));
    expect(p.prepared, isFalse);
    expect(p.keepTimer, isNull);
    expect(w.memory.heldCount, 1);
    expect(await w.playthroughs.servableNow(key), isTrue);
    expect(w.failureOf(u), isNull);
  });

  test('a failed prepare records nothing; a later open runs urgent', () async {
    w.fixture.status(0, 404);
    final u = w.url();
    await w.prepare(u);
    await settled(w.key(u));
    expect(w.playthroughs.lookup(w.key(u)), isNull);
    expect(w.failureOf(u), isNull);
    expect(w.memory.heldCount, 0);
    expect((await w.open(u))?.format, 'mp3');
    expect(w.runner.calls.map((c) => c.urgent), [false, true]);
  });

  test('an engine open of the same URL ends a prepare still opening', () async {
    w.hold({'song-1'});
    final u = w.url();
    await w.prepare(u);
    await until(() => w.runner.calls.length == 1);
    expect((await w.open(u))?.format, 'mp3');
    expect(w.runner.cancelled, hasLength(1));
    expect(w.runner.calls.map((c) => c.urgent), [false, true]);
    expect(w.failureOf(u), isNull);
  });

  test(
    'a running prepare never blocks the next track of the install',
    () async {
      w.hold({'c'});
      final c = w.url(item: 'c');
      final d = w.url(item: 'd');
      await w.prepare(c);
      await until(() => w.runsOf('c').length == 1);
      expect((await w.open(d))?.format, 'mp3');
      expect(w.runner.cancelled.map(itemOf), ['c']);
      expect(w.runsOf('d').single.urgent, isTrue);
      expect(w.failureOf(c), isNull);
      expect(w.failureOf(d), isNull);
      expect(w.playthroughs.lookup(w.key(c)), isNull);
      expect(w.runner.maxInFlight, lessThanOrEqualTo(2));
    },
  );

  test('a prepare waiting in the queue is removed by an engine open', () async {
    final gates = w.hold({'d'});
    final d = w.url(item: 'd');
    final c = w.url(item: 'c');
    final e = w.url(item: 'e');
    final opening = w.open(d);
    await until(() => w.runsOf('d').length == 1);
    await w.prepare(c);
    // reuse-ok: test-real-sleep: negative-wait: a prepare that was not asked for must not have run; the check follows
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(w.runsOf('c'), isEmpty);
    expect(w.playthroughs.lookup(w.key(c)), isNotNull);
    final other = w.open(e);
    await until(() => w.playthroughs.lookup(w.key(c)) == null);
    gates['d']!.complete(
      const RunUnavailable(RunUnavailableReason.notInstalled),
    );
    expect(await opening, isNull);
    expect((await other)?.format, 'mp3');
    expect(w.runsOf('c'), isEmpty);
    expect(w.failureOf(c), isNull);
  });

  test('a newer prepare ends the older one', () async {
    final a = w.url(item: 'a');
    final b = w.url(item: 'b');
    await w.prepare(a);
    await settled(w.key(a));
    final first = w.playthroughs.lookup(w.key(a))!;
    await w.prepare(b);
    expect(first.ended, isTrue);
    expect(first.head, isNull);
    expect(w.playthroughs.lookup(w.key(a)), isNull);
    expect(w.playthroughs.lookup(w.key(b)), isNotNull);
    expect(w.failureOf(a), isNull);
  });

  test('two engine opens resolving: a prepare runs nothing', () async {
    w.hold({'d', 'e'});
    final opening = [w.open(w.url(item: 'd')), w.open(w.url(item: 'e'))];
    await until(() => w.playthroughs.resolving(w.installId) == 2);
    final c = w.url(item: 'c');
    await w.prepare(c);
    expect(w.playthroughs.lookup(w.key(c)), isNull);
    expect(w.runsOf('c'), isEmpty);
    expect(w.runner.maxInFlight, lessThanOrEqualTo(2));
    w.playthroughs.close();
    await Future.wait(opening);
  });

  test('an unused prepare ends after the keep time, releasing all', () async {
    final base = w.manual.pendingTimers;
    final u = w.url();
    await w.prepare(u);
    await settled(w.key(u));
    final p = w.playthroughs.lookup(w.key(u))!;
    w.manual.advance(w.limits.prepareKeep - const Duration(seconds: 1));
    expect(p.ended, isFalse);
    w.manual.advance(const Duration(seconds: 1));
    expect(p.ended, isTrue);
    expect(p.head, isNull);
    expect(w.playthroughs.lookup(w.key(u)), isNull);
    expect(w.memory.heldCount, 0);
    expect(w.failureOf(u), isNull);
    expect(w.manual.pendingTimers, base);
  });

  test('an adopted prepare is not cancelled by a later engine open', () async {
    final a = w.url(item: 'a');
    await w.prepare(a);
    await settled(w.key(a));
    expect(await w.open(a), isNotNull);
    final p = w.playthroughs.lookup(w.key(a))!;
    expect(await w.open(w.url(item: 'b')), isNotNull);
    expect(p.ended, isFalse);
    expect(p.token.isCancelled, isFalse);
  });

  test('removing the install ends a prepare without a record', () async {
    final u = w.url();
    await w.prepare(u);
    await settled(w.key(u));
    await w.remove();
    expect(w.playthroughs.lookup(w.key(u)), isNull);
    expect(w.failureOf(u), isNull);
  });

  group('prepare does nothing', () {
    test('for a locked install', () async {
      w.locked = {w.installId};
      await w.prepare(w.url());
      expect(w.runner.calls, isEmpty);
      expect(w.failureOf(w.url()), isNull);
    });

    test('for another generation or a foreign token', () async {
      await w.prepare(w.url(gen: 1));
      final foreign = Uri.parse(
        w.url().toString().replaceFirst(w.token.value, 'x' * 32),
      );
      await w.prepare(foreign);
      expect(w.runner.calls, isEmpty);
      expect(w.playthroughs.count, 0);
    });

    test('after the registry closed', () async {
      w.playthroughs.close();
      await w.prepare(w.url());
      expect(w.runner.calls, isEmpty);
      expect(w.playthroughs.count, 0);
    });

    test('for a URL that is live, a dead one included', () async {
      final u = w.url();
      expect(await w.open(u), isNotNull);
      await w.prepare(u);
      expect(w.runner.calls, hasLength(1));
      final p = w.playthroughs.lookup(w.key(u))!;
      p.dead = plainFailure(RemoteFailureKind.track, w.installId, 'Audius');
      await w.prepare(u);
      expect(w.runner.calls, hasLength(1));
      expect(identical(w.playthroughs.lookup(w.key(u)), p), isTrue);
    });
  });
}
