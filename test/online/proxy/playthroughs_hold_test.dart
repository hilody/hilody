import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/playthroughs.dart';
import 'package:kanaru/src/playback/data/stream_proxy/proxy_refusal.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';

import 'support/proxy_world.dart';

/// A cut record stays while the engine counts the URL and lives the normal
/// two minutes only after the engine abandons it.
void main() {
  late ProxyWorld w;

  setUp(() async => w = await ProxyWorld.start());
  tearDown(() => w.close());

  void later(Duration d) => w.manual.advance(d);

  /// Opens [u] as the engine would; returns its abandon completer.
  Future<Completer<void>> engineOpens(Uri u) async {
    final abandon = Completer<void>();
    expect(await w.open(u, abandon), isNotNull);
    return abandon;
  }

  void cut(Uri u, ProxyRefusal why) {
    final p = w.playthroughs.lookup(w.key(u))!;
    w.playthroughs.fail(p.url, p.seq, p.installId, why);
  }

  Future<void> abandon(Completer<void> c) async {
    c.complete();
    await pumpEventQueue();
  }

  test('a cut is held while counted, then lives two minutes', () async {
    final u = w.url();
    final engine = await engineOpens(u);
    cut(u, ProxyRefusal.timeout);
    later(const Duration(minutes: 20));
    expect(w.failureOf(u)?.kind, RemoteFailureKind.busy);
    await abandon(engine);
    expect(w.memory.heldCount, 0);
    later(const Duration(seconds: 119));
    expect(w.failureOf(u), isNotNull);
    later(const Duration(seconds: 2));
    expect(w.failureOf(u), isNull);
  });

  test('a dropped install keeps its record until the engine lets go', () async {
    final u = w.url();
    final engine = await engineOpens(u);
    w.playthroughs.dropInstall(w.installId);
    expect(w.playthroughs.count, 0);
    later(const Duration(minutes: 20));
    expect(w.failureOf(u)?.kind, RemoteFailureKind.sourceRemoved);
    expect(w.memory.heldCount, 1);
    await abandon(engine);
    later(const Duration(seconds: 121));
    expect(w.failureOf(u), isNull);
    expect(w.memory.heldCount, 0);
  });

  test('a dead server keeps its busy record the same way', () async {
    final u = w.url();
    final engine = await engineOpens(u);
    w.playthroughs.endAll();
    later(const Duration(minutes: 20));
    expect(w.failureOf(u)?.kind, RemoteFailureKind.busy);
    await abandon(engine);
    later(const Duration(seconds: 121));
    expect(w.failureOf(u), isNull);
    expect(w.memory.heldCount, 0);
  });

  test('a failed open is not held: the normal two minutes', () async {
    w.fixture.status(0, 404);
    final u = w.url();
    expect(await w.open(u), isNull);
    expect(w.failureOf(u), isNotNull);
    expect(w.memory.heldCount, 0);
    later(const Duration(seconds: 121));
    expect(w.failureOf(u), isNull);
  });

  test('close releases every hold', () async {
    final u = w.url();
    await engineOpens(u);
    expect(w.memory.heldCount, 1);
    w.playthroughs.close();
    expect(w.memory.heldCount, 0);
  });

  test('a newer playthrough keeps its hold when the old one settles', () async {
    final u = w.url();
    final first = await engineOpens(u);
    w.playthroughs.endAll();
    await engineOpens(u);
    cut(u, ProxyRefusal.timeout);
    await abandon(first);
    later(const Duration(minutes: 20));
    expect(w.failureOf(u), isNotNull);
    expect(w.memory.heldCount, 1);
  });

  test('an older call still counted keeps the record after a newer one '
      'is abandoned', () async {
    final u = w.url();
    final first = await engineOpens(u);
    w.playthroughs.endAll();
    final second = await engineOpens(u);
    cut(u, ProxyRefusal.timeout);
    await abandon(second);
    later(const Duration(minutes: 20));
    expect(w.failureOf(u), isNotNull);
    expect(w.memory.heldCount, 1);
    await abandon(first);
    expect(w.memory.heldCount, 0);
    later(const Duration(seconds: 119));
    expect(w.failureOf(u), isNotNull);
    later(const Duration(seconds: 2));
    expect(w.failureOf(u), isNull);
  });

  test('a later successful open clears an older cut', () async {
    final u = w.url();
    final first = await engineOpens(u);
    cut(u, ProxyRefusal.timeout);
    await abandon(first);
    await engineOpens(u);
    expect(w.failureOf(u), isNull);
  });
}
