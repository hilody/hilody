import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/proxy/install_view.dart';
import 'package:hilody/src/online/data/proxy/playthroughs.dart';
import 'package:hilody/src/online/data/run/streaming_run_client.dart';
import 'package:hilody/src/plugins/data/net/plugin_http.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';

import 'support/proxy_world.dart';

import '../../support/async_settle.dart';

void main() {
  late ProxyWorld w;

  setUp(() async => w = await ProxyWorld.start());
  tearDown(() => w.close());

  void expectRecord(Uri u, RemoteFailureKind kind) {
    final f = w.failureOf(u);
    expect(f?.kind, kind);
    expect(f?.installId, w.installId);
    expect(f?.sourceName, 'Audius');
  }

  test('removed at start: null with sourceRemoved recorded first', () async {
    final u = w.url();
    await w.remove();
    var done = false;
    final result = w.open(u).whenComplete(() => done = true);
    expect(await result, isNull);
    expect(done, isTrue);
    expectRecord(u, RemoteFailureKind.sourceRemoved);
  });

  test('removed during the resolve: run cancelled, no later offline', () async {
    w.runner.blockUntilCancelled(w.installId, 'music.stream');
    final u = w.url();
    final result = w.open(u);
    await until(() => w.runner.calls.isNotEmpty);
    await w.remove();
    expect(await result, isNull);
    expect(w.runner.cancelled, hasLength(1));
    await pumpEventQueue();
    expectRecord(u, RemoteFailureKind.sourceRemoved);
    expect(w.playthroughs.count, 0);
  });

  test('removed at the end gate await keeps sourceRemoved', () async {
    w.onGate = (call) async {
      if (call == 2) await w.remove();
    };
    final u = w.url();
    expect(await w.open(u), isNull);
    expectRecord(u, RemoteFailureKind.sourceRemoved);
    expect(w.playthroughs.count, 0);
  });

  test('locked at start records proLocked', () async {
    w.locked = {w.installId};
    final u = w.url();
    expect(await w.open(u), isNull);
    expectRecord(u, RemoteFailureKind.proLocked);
    expect(w.runner.calls, isEmpty);
  });

  test('locked at the end gate await records proLocked', () async {
    w.onGate = (call) async {
      if (call == 2) w.locked = {w.installId};
    };
    final u = w.url();
    expect(await w.open(u), isNull);
    expectRecord(u, RemoteFailureKind.proLocked);
    expect(w.playthroughs.count, 0);
  });

  test('the locked set comes only from the fake', () async {
    w.locked = {'someone-else'};
    expect(await w.open(w.url()), isNotNull);
    expect(w.lockCalls, greaterThanOrEqualTo(2));
  });

  test('a gate that throws is busy', () async {
    w.lockError = StateError('x');
    final u = w.url();
    expect(await w.open(u), isNull);
    expectRecord(u, RemoteFailureKind.busy);
    expect(w.runner.calls, isEmpty);
  });

  test('an old generation is sourceRemoved after a reinstall', () async {
    final old = w.url();
    await w.reinstall();
    expect(await w.open(old), isNull);
    expectRecord(old, RemoteFailureKind.sourceRemoved);
    expect(await w.open(w.url()), isNotNull);
  });

  test(
    'a reinstall drops the open playthrough of the old generation',
    () async {
      final old = w.url();
      await w.open(old);
      expect(w.playthroughs.count, 1);
      await w.reinstall();
      expect(w.playthroughs.count, 0);
      expect(await w.playthroughs.servableNow(w.key(old)), isFalse);
    },
  );

  test('servableNow records a lock and a drop before it answers no', () async {
    final u = w.url();
    await w.open(u);
    w.locked = {w.installId};
    expect(await w.playthroughs.servableNow(w.key(u)), isFalse);
    expectRecord(u, RemoteFailureKind.proLocked);
    w.locked = {};
    w.lockError = StateError('x');
    expect(await w.playthroughs.servableNow(w.key(u)), isFalse);
    // A lock is final for its episode: a milder record does not replace it.
    expectRecord(u, RemoteFailureKind.proLocked);
  });

  test('an unknown gate at GET is busy', () async {
    final u = w.url();
    await w.open(u);
    w.lockError = StateError('x');
    expect(await w.playthroughs.servableNow(w.key(u)), isFalse);
    expectRecord(u, RemoteFailureKind.busy);
  });

  test('a success clears an older failure of the same url', () async {
    final u = w.url();
    w.locked = {w.installId};
    await w.open(u);
    w.locked = {};
    expect(await w.open(u), isNotNull);
    expect(w.failureOf(u), isNull);
  });

  test('a URL the proxy did not make is refused without a record', () async {
    final stranger = Uri.parse(
      'http://127.0.0.1:1/not-the-token/source-plugin/${w.installId}/1/x',
    );
    expect(await w.open(stranger), isNull);
    expect(w.memory.of(w.key(stranger)), isNull);
    final other = Uri.parse('http://127.0.0.1:1/');
    expect(await w.open(other), isNull);
  });

  test('a late abandon after the options releases the ref', () async {
    final abandon = Completer<void>();
    final u = w.url();
    await w.open(u, abandon);
    final p = w.playthroughs.lookup(w.key(u))!;
    abandon.complete();
    await pumpEventQueue();
    expect(p.refs, 0);
    expect(w.playthroughs.count, 0);
  });

  test('an abandon that wins the end gate await takes no ref', () async {
    final abandon = Completer<void>();
    w.onGate = (call) async {
      if (call == 2) abandon.complete();
    };
    final u = w.url();
    expect(await w.open(u, abandon), isNull);
    expect(w.playthroughs.count, 0);
    expect(w.failureOf(u), isNull);
  });

  test('an abandon during the first gate check records nothing', () async {
    final abandon = Completer<void>();
    w.onGate = (call) async {
      if (call == 1) abandon.complete();
    };
    final u = w.url();
    expect(await w.open(u, abandon), isNull);
    expect(w.runner.calls, isEmpty);
    expect(w.failureOf(u), isNull);
    expect(w.playthroughs.count, 0);
  });

  test('close while a call waits records nothing', () async {
    w.runner.blockUntilCancelled(w.installId, 'music.stream');
    final u = w.url();
    final result = w.open(u);
    await until(() => w.runner.calls.isNotEmpty);
    w.playthroughs.close();
    expect(await result, isNull);
    expect(w.failureOf(u), isNull);
    expect(w.playthroughs.count, 0);
  });

  test('nothing starts after close, even from a gate await', () async {
    w.onGate = (call) async {
      if (call == 1) w.playthroughs.close();
    };
    final u = w.url();
    expect(await w.open(u), isNull);
    expect(w.runner.calls, isEmpty);
    expect(w.playthroughs.count, 0);
    expect(w.failureOf(u), isNull);
  });

  test('a run cancelled from outside is busy, never silent', () async {
    w.runner.on(
      w.installId,
      'music.stream',
      (_, _) => const RunCancelled(RunCancelReason.pluginChanged),
    );
    final u = w.url();
    expect(await w.open(u), isNull);
    expect(w.failureOf(u)?.kind, RemoteFailureKind.busy);
  });

  test('a rows snapshot that never arrives is busy timeout at 41 s', () async {
    final playthroughs = Playthroughs(
      token: w.token,
      installs: _NeverReady(),
      gate: w.gate,
      runs: StreamingRunClient(w.runner, run: <R>(f) async => f()),
      http: PluginHttpClient(),
      memory: w.memory,
      clock: w.clock,
      limits: w.limits,
    );
    final u = w.url();
    final result = playthroughs.open(u, Completer<void>().future);
    await pumpEventQueue();
    w.manual.advance(const Duration(seconds: 41));
    expect(await result, isNull);
    final f = w.failureOf(u);
    expect(f?.kind, RemoteFailureKind.busy);
    expect(f?.code, 'timeout');
    expect(w.manual.pendingTimers, 0);
  });
}

class _NeverReady implements InstallLookup {
  @override
  bool get isReady => false;
  @override
  Future<void> get ready => Completer<void>().future;
  @override
  InstallView? view(String installId) => null;
  @override
  String? nameOf(String installId) => null;
}
