import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';

import '../data/install_test_support.dart';
import 'support/fake_plugin_engine.dart';
import 'support/runner_support.dart';

void main() {
  late InstallHarness h;
  late RunnerHarness r;
  late FakePluginEngine engine;
  late Map<String, Completer<void>> gates;

  Future<void> start({Duration urgentWait = const Duration(seconds: 5)}) async {
    gates = {};
    engine = FakePluginEngine((request, _) async {
      await (gates[request.inputJson] ??= Completer<void>()).future;
      return FakePluginEngine.okResult();
    });
    h = InstallHarness();
    r = RunnerHarness(h, engine: engine, slots: 1, urgentWait: urgentWait);
    await r.install();
  }

  tearDown(() async {
    for (final g in gates.values) {
      if (!g.isCompleted) g.complete();
    }
    r.dispose();
    await h.dispose();
  });

  Future<RunOutcome> run(String n, {bool urgent = false}) =>
      r.runner.run(runRequest(input: n, urgent: urgent));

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
}
