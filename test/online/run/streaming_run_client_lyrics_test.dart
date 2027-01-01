import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/run/install_run_queue.dart';
import 'package:hilody/src/online/data/run/streaming_run_client.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../lyrics/support/fake_plugin_runner.dart';

const id = 'inst';

void main() {
  late FakePluginRunner runner;
  late InstallRunQueue queue;
  late StreamingRunClient client;

  setUp(() {
    runner = FakePluginRunner();
    queue = InstallRunQueue();
    client = StreamingRunClient(runner, queue: queue);
  });

  test(
    'the request: an object input, never logged, own kind and limits',
    () async {
      runner.answer(id, 'music.lyrics', const RunOk('null'));
      final outcome = await client.lyrics(id, 'track-7');
      expect(outcome, isA<RunOk>());
      final call = runner.calls.single;
      expect(call.script, 'music.lyrics');
      expect(call.input, {'id': 'track-7'});
      expect(call.logInput, isFalse);
      expect(call.kinds, {PluginKind.streaming});
      expect(call.timeout, pageRunTimeout);
      expect(call.urgent, isFalse);
      expect(call.pausesOnRateLimit, isFalse);
      expect(lyricsQueueWait, const Duration(seconds: 10));
    },
  );

  test('an empty item id is a bug of the caller', () {
    expect(() => client.lyrics(id, ''), throwsArgumentError);
  });

  test('a guard answer ends the call and nothing runs', () async {
    runner.answer(id, 'music.lyrics', const RunOk('null'));
    final outcome = await client.lyrics(
      id,
      'a',
      guard: () async => const RunUnavailable(RunUnavailableReason.noScript),
    );
    expect(outcome, isA<RunUnavailable>());
    expect(runner.calls, isEmpty);
  });

  test('a non-urgent stream cuts the run once; it runs again', () async {
    var runs = 0;
    runner
      ..on(id, 'music.lyrics', (_, _) {
        runs++;
        return runs == 1
            ? Completer<RunOutcome>().future
            : lyricsAnswer(plain: 'words');
      })
      ..answer(id, 'music.stream', const RunOk('{}'));
    final lyrics = client.lyrics(id, 'a');
    await pumpEventQueue();
    await client.stream(id, 'a', urgent: false);
    expect(await lyrics, isA<RunOk>());
    expect(runs, 2);
    expect(runner.calls.map((c) => c.script), [
      'music.lyrics',
      'music.stream',
      'music.lyrics',
    ]);
  });

  test('cut twice is busy', () async {
    runner
      ..blockUntilCancelled(id, 'music.lyrics')
      ..answer(id, 'music.stream', const RunOk('{}'));
    final lyrics = client.lyrics(id, 'a');
    await pumpEventQueue();
    final first = client.stream(id, 'a', urgent: false);
    await pumpEventQueue();
    // The second run of lyrics is next in line behind more streams.
    final second = client.stream(id, 'b', urgent: false);
    await pumpEventQueue();
    await Future.wait([first, second]);
    await pumpEventQueue();
    expect(await lyrics, isA<RunBusy>());
  });

  testWidgets('cut once, streams keep coming: busy after the second wait', (
    tester,
  ) async {
    final hold = Completer<RunOutcome>();
    runner
      ..blockUntilCancelled(id, 'music.lyrics')
      ..on(id, 'music.stream', (_, _) => hold.future);
    RunOutcome? result;
    unawaited(client.lyrics(id, 'a').then((r) => result = r));
    await tester.pump();
    unawaited(client.stream(id, 'a', urgent: false));
    await tester.pump(const Duration(seconds: 9));
    expect(result, isNull);
    await tester.pump(const Duration(seconds: 2));
    expect(result, isA<RunBusy>());
    hold.complete(const RunOk('{}'));
    await tester.pump();
  });

  testWidgets('a wait over the limit is busy and runs nothing', (tester) async {
    final gate = Completer<void>();
    final holder = queue.run(id, (_) => gate.future);
    RunOutcome? result;
    unawaited(client.lyrics(id, 'a').then((r) => result = r));
    await tester.pump(const Duration(seconds: 11));
    expect(result, isA<RunBusy>());
    gate.complete();
    await holder;
    expect(runner.calls, isEmpty);
  });

  test('the caller\'s own cancel is RunCancelled(caller)', () async {
    runner.blockUntilCancelled(id, 'music.lyrics');
    final cancel = RunCancel();
    final lyrics = client.lyrics(id, 'a', cancel: cancel);
    await pumpEventQueue();
    cancel.cancel();
    final outcome = await lyrics;
    expect(outcome, isA<RunCancelled>());
    expect((outcome as RunCancelled).reason, RunCancelReason.caller);
    expect(queue.isIdle(id), isTrue);
  });

  test('cancelled while waiting for the turn', () async {
    final gate = Completer<void>();
    final holder = queue.run(id, (_) => gate.future);
    final cancel = RunCancel();
    final lyrics = client.lyrics(id, 'a', cancel: cancel);
    await pumpEventQueue();
    cancel.cancel();
    final outcome = await lyrics;
    expect((outcome as RunCancelled).reason, RunCancelReason.caller);
    gate.complete();
    await holder;
    expect(runner.calls, isEmpty);
  });

  test('a non-urgent stream does not cut a search', () async {
    final searchDone = Completer<RunOutcome>();
    runner
      ..on(id, 'music.search', (_, _) => searchDone.future)
      ..answer(id, 'music.stream', const RunOk('{}'));
    final search = client.search(id, 'q', aiOptions: null);
    await pumpEventQueue();
    final stream = client.stream(id, 'a', urgent: false);
    await pumpEventQueue();
    expect(runner.cancelled, isEmpty);
    searchDone.complete(const RunOk('{"items":[]}'));
    await Future.wait([search, stream]);
    expect(runner.calls.map((c) => c.script), ['music.search', 'music.stream']);
    expect(runner.cancelled, isEmpty);
  });
}
