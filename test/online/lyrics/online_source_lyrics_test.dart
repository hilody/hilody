import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/lyrics/online_source_lyrics.dart';
import 'package:kanaru/src/online/data/proxy/install_view.dart';
import 'package:kanaru/src/online/data/run/install_run_queue.dart';
import 'package:kanaru/src/online/data/run/streaming_run_client.dart';
import 'package:kanaru/src/plugins/data/run/run_cancel.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';

import '../../lyrics/support/fake_plugin_runner.dart';

const id = 'inst';

InstallView view({String? account = 'acc'}) => InstallView(
  installId: id,
  name: 'Source',
  installedAt: 1,
  account: account,
  manifestHosts: const {},
  consentedHosts: const {},
);

void main() {
  late FakePluginRunner runner;
  late InstallRunQueue queue;
  late Set<String> locked;
  late InstallView? live;
  late bool lockReadFails;
  late OnlineSourceLyrics port;

  setUp(() {
    runner = FakePluginRunner()..answer(id, 'lyrics', lyricsAnswer(plain: 'w'));
    queue = InstallRunQueue();
    locked = {};
    live = view();
    lockReadFails = false;
    port = OnlineSourceLyrics(
      runs: StreamingRunClient(runner, queue: queue),
      lockedIds: () async {
        if (lockReadFails) throw StateError('no gate');
        return locked;
      },
      viewOf: (_) async => live,
    );
  });

  void expectUnavailable(RunOutcome o) => expect(o, isA<RunUnavailable>());

  test('runs the script with {id}, input not logged', () async {
    final o = await port.run(id, 'track-1', account: 'acc');
    expect(o, isA<RunOk>());
    expect(runner.calls.single.input, {'id': 'track-1'});
    expect(runner.calls.single.logInput, isFalse);
  });

  test('a locked install runs nothing', () async {
    locked = {id};
    expectUnavailable(await port.run(id, 'a', account: 'acc'));
    expect(runner.calls, isEmpty);
  });

  test('a lock that cannot be read counts as locked', () async {
    lockReadFails = true;
    expectUnavailable(await port.run(id, 'a', account: 'acc'));
    expect(runner.calls, isEmpty);
  });

  test('locked between queueing and the turn runs nothing', () async {
    final gate = Completer<void>();
    final holder = queue.run(id, (_) => gate.future);
    final run = port.run(id, 'a', account: 'acc');
    await pumpEventQueue();
    locked = {id};
    gate.complete();
    await holder;
    expectUnavailable(await run);
    expect(runner.calls, isEmpty);
  });

  test('an account other than the install\'s runs nothing', () async {
    expectUnavailable(await port.run(id, 'a', account: 'other'));
    expectUnavailable(await port.run(id, 'a'));
    expect(runner.calls, isEmpty);
  });

  test('the account changing before the turn runs nothing', () async {
    final gate = Completer<void>();
    final holder = queue.run(id, (_) => gate.future);
    final run = port.run(id, 'a', account: 'acc');
    await pumpEventQueue();
    live = view(account: 'changed');
    gate.complete();
    await holder;
    expectUnavailable(await run);
    expect(runner.calls, isEmpty);
  });

  test('a removed install runs nothing', () async {
    live = null;
    expectUnavailable(await port.run(id, 'a', account: 'acc'));
    expect(runner.calls, isEmpty);
  });

  test('a track without account matches an install without account', () async {
    live = view(account: null);
    expect(await port.run(id, 'a'), isA<RunOk>());
  });

  test('an install lookup that throws runs nothing', () async {
    final broken = OnlineSourceLyrics(
      runs: StreamingRunClient(runner, queue: queue),
      lockedIds: () async => {},
      viewOf: (_) async => throw StateError('rows'),
    );
    expectUnavailable(await broken.run(id, 'a', account: 'acc'));
    expect(runner.calls, isEmpty);
  });

  test('never throws: an empty id is an internal failure', () async {
    final o = await port.run(id, '', account: 'acc');
    expect(o, isA<RunFailed>());
    expect((o as RunFailed).reason, RunFailReason.internal);
  });

  testWidgets('a queue wait over the limit is busy', (tester) async {
    final gate = Completer<void>();
    final holder = queue.run(id, (_) => gate.future);
    RunOutcome? result;
    unawaited(port.run(id, 'a', account: 'acc').then((r) => result = r));
    await tester.pump(const Duration(seconds: 11));
    expect(result, isA<RunBusy>());
    gate.complete();
    await holder;
    expect(runner.calls, isEmpty);
  });

  test('the caller\'s cancel is RunCancelled(caller)', () async {
    runner.blockUntilCancelled(id, 'lyrics');
    final cancel = RunCancel();
    final run = port.run(id, 'a', account: 'acc', cancel: cancel);
    await pumpEventQueue();
    cancel.cancel();
    final o = await run;
    expect((o as RunCancelled).reason, RunCancelReason.caller);
  });
}
