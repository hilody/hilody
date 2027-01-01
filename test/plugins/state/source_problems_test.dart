import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/domain/run/run_request.dart';
import 'package:hilody/src/plugins/state/install_ops.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';
import 'package:hilody/src/plugins/state/source_problems_provider.dart';

import '../../online/run/support/late_runner.dart';
import '../data/store_test_support.dart';
import 'state_test_support.dart';

void main() {
  late ProviderContainer container;
  late SourceProblems problems;

  SourceProblem problem(String words) =>
      SourceProblem(text: (_) => words, shortText: (_) => words);

  Iterable<SourceRun> held() => container.read(sourceProblemsProvider).keys;

  setUp(() {
    container = ProviderContainer();
    addTearDown(container.dispose);
    problems = container.read(sourceProblemsProvider.notifier)
      ..attach('i', problem('a'), songId: 'a')
      ..attach('i', problem('b'), songId: 'b')
      ..attach('i', problem('page'))
      ..attach('j', problem('a'), songId: 'a');
  });

  test('two songs keep their own words', () {
    final map = container.read(sourceProblemsProvider);
    expect(map, hasLength(4));
    expect(
      map[(installId: 'i', songId: 'a')],
      isNot(same(map[(installId: 'i', songId: 'b')])),
    );
  });

  test('a run drops the words of what it runs, no other', () {
    problems.runStarted('i', 'music.stream', {'id': 'a'});
    expect(held(), hasLength(3));
    expect(held(), isNot(contains((installId: 'i', songId: 'a'))));

    problems.runStarted('i', 'music.suggest', {'query': 'q'});
    problems.runStarted('i', 'music.lyrics', {'id': 'b'});
    expect(held(), hasLength(3));

    problems.runStarted('i', 'music.search', {'query': 'q'});
    expect(held(), {
      (installId: 'i', songId: 'b'),
      (installId: 'j', songId: 'a'),
    });
  });

  test('an extension takes back the words of one run', () {
    problems.detach('i', songId: 'a');
    expect(held(), hasLength(3));
    expect(held(), isNot(contains((installId: 'i', songId: 'a'))));

    problems.detach('i');
    expect(held(), {
      (installId: 'i', songId: 'b'),
      (installId: 'j', songId: 'a'),
    });
  });

  test('removing a plugin drops all of its words', () {
    problems.forget('i');
    expect(held(), [(installId: 'j', songId: 'a')]);
  });

  test('a stream that gives up waiting drops its own song\'s words', () async {
    final runner = LateRunner();
    final app = ProviderContainer(
      overrides: [pluginRunnerProvider.overrideWithValue(runner)],
    );
    addTearDown(app.dispose);
    app.read(sourceProblemsProvider.notifier)
      ..attach('i', problem('a'), songId: 'a')
      ..attach('i', problem('b'), songId: 'b');
    final client = app.read(streamingRunClientProvider);
    // Holds the install's one turn.
    final first = client.stream('i', 'x');
    await pumpEventQueue();
    final waiting = await client.stream('i', 'a', maxWait: Duration.zero);
    expect((waiting as OnlineFailed).failure.kind, OnlineFailureKind.busy);
    expect(runner.calls, hasLength(1));
    expect(app.read(sourceProblemsProvider).keys, [
      (installId: 'i', songId: 'b'),
    ]);
    runner.finish(0, const RunCancelled(RunCancelReason.caller));
    await first;
  });

  test('the app runner and removal reach the words', () async {
    final harness = StateHarness();
    addTearDown(harness.dispose);
    await harness.started();
    final app = harness.container;
    final id = testInstallId(1);
    app.read(sourceProblemsProvider.notifier)
      ..attach(id, problem('a'), songId: 'a')
      ..attach(id, problem('page'));

    await app
        .read(pluginRunnerProvider)
        .run(
          PluginRunRequest(
            installId: id,
            script: 'music.stream',
            input: {'id': 'a'},
            timeout: const Duration(seconds: 1),
          ),
        );
    expect(app.read(sourceProblemsProvider).keys, [
      (installId: id, songId: null),
    ]);

    await app.read(installOpsProvider).remove(id);
    expect(app.read(sourceProblemsProvider), isEmpty);
  });
}
