import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../data/install_test_support.dart';
import 'support/fake_plugin_engine.dart';
import 'support/runner_support.dart';

void main() {
  late InstallHarness h;
  late RunnerHarness r;
  late FakePluginEngine engine;
  late Map<String, Completer<void>> gates;

  Future<void> start({
    Duration urgentWait = const Duration(seconds: 5),
    int slots = 1,
    int reserved = 0,
  }) async {
    gates = {};
    engine = FakePluginEngine((request, _) async {
      await (gates[request.inputJson] ??= Completer<void>()).future;
      return FakePluginEngine.okResult();
    });
    h = InstallHarness();
    r = RunnerHarness(
      h,
      engine: engine,
      slots: slots,
      reserved: reserved,
      urgentWait: urgentWait,
    );
    await r.install();
  }

  tearDown(() async {
    for (final g in gates.values) {
      if (!g.isCompleted) g.complete();
    }
    r.dispose();
    await h.dispose();
  });

  Future<RunOutcome> run(
    String n, {
    bool urgent = false,
    bool forPlayback = false,
  }) => r.runner.run(
    runRequest(input: n, urgent: urgent, forPlayback: forPlayback),
  );

  test(
    'an urgent run takes the freed slot before earlier queued runs',
    () async {
      await start();
      final held = run('held');
      await engine.started;
      final page1 = run('page1');
      final page2 = run('page2');
      final urgent = run('urgent', urgent: true);
      await pumpEventQueue();
      gates['"held"']!.complete();
      await pumpEventQueue();
      expect(engine.requests.map((q) => q.inputJson), ['"held"', '"urgent"']);
      gates['"urgent"']!.complete();
      gates['"page1"'] = Completer<void>()..complete();
      gates['"page2"'] = Completer<void>()..complete();
      final all = await Future.wait([held, page1, page2, urgent]);
      expect(all, everyElement(isA<RunOk>()));
      expect(engine.requests.map((q) => q.inputJson), [
        '"held"',
        '"urgent"',
        '"page1"',
        '"page2"',
      ]);
    },
  );

  test('an urgent run with no slot freed in time is busy', () async {
    await start(urgentWait: const Duration(milliseconds: 40));
    final held = run('held');
    await engine.started;
    expect(await run('urgent', urgent: true), isA<RunBusy>());
    expect(engine.requests, hasLength(1));
    gates['"held"']!.complete();
    expect(await held, isA<RunOk>());
    gates['"after"'] = Completer<void>()..complete();
    expect(await run('after'), isA<RunOk>());
  });

  test('a playback run starts while eleven runs and the queue hold the rest', () async {
    await start(slots: 12, reserved: 1);
    // Setup reads the database: wait for the engine, not for a number of turns.
    Future<void> reached(int count) async {
      while (engine.requests.length < count) {
        await pumpEventQueue();
      }
    }

    final held = [for (var i = 0; i < 11; i++) run('held$i')];
    await reached(11);
    final page = run('page');
    final urgent = run('urgent', urgent: true);
    final play = run('play', urgent: true, forPlayback: true);
    await reached(12);
    // Asked for first, the others would have taken the twelfth slot.
    expect(engine.requests.last.inputJson, '"play"');
    await pumpEventQueue();
    expect(engine.requests, hasLength(12));

    for (final name in ['play', 'page', 'urgent']) {
      (gates['"$name"'] ??= Completer<void>()).complete();
    }
    for (var i = 0; i < 11; i++) {
      gates['"held$i"']!.complete();
    }
    final all = await Future.wait([...held, page, urgent, play]);
    expect(all, everyElement(isA<RunOk>()));
  });
}
