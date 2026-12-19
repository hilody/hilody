import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/card_results.dart';
import 'package:hilody/src/ai/domain/loop/loop_driver.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/domain/output/chat_outcome.dart';
import 'package:hilody/src/ai/domain/permission.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool.dart';
import 'package:hilody/src/ai/domain/tools/item_caps.dart';
import 'package:hilody/src/ai/domain/tools/queue_write_tools.dart';
import 'package:hilody/src/ai/domain/tools/tool_env.dart';
import 'package:hilody/src/ai/domain/tools/write_tool_base.dart';

import '../../../support/async_settle.dart';
import '../tools/fake_tool_env.dart';
import 'loop_fixtures.dart';

/// Real [QueueTracksTool] that only exposes the `env.cancelled` callback passed
/// to [plan] so tests can synchronize with the timeout firing without sleeping.
class _ObservingQueueTracks extends QueueTracksTool {
  const _ObservingQueueTracks(this.onPlan);

  final void Function(bool Function() cancelled) onPlan;

  @override
  Future<WritePlan> plan(Map<String, Object?> args, ToolEnv env) {
    onPlan(env.cancelled);
    return super.plan(args, env);
  }
}

/// Real [QueueTracksTool] that signals when [run] finishes (after `plan`,
/// `env.cancelled()` and any `execute`), so tests can await completion instead
/// of draining a fixed number of event turns.
class _CompletingQueueTracks extends QueueTracksTool {
  const _CompletingQueueTracks(this.onRunComplete);

  final void Function(ToolOutcome outcome) onRunComplete;

  @override
  Future<ToolOutcome> run(Map<String, Object?> args, ToolEnv env) async {
    final outcome = await super.run(args, env);
    onRunComplete(outcome);
    return outcome;
  }
}

class _DelayedLibrary extends FakeLibrary {
  _DelayedLibrary({this.playableGate, this.onPlayableEnter});

  final Completer<void>? playableGate;
  final void Function()? onPlayableEnter;

  @override
  Future<({List<TrackRow> visible, List<int> absent})> playableOf(
    List<int> ids,
  ) async {
    onPlayableEnter?.call();
    if (playableGate != null) await playableGate!.future;
    return super.playableOf(ids);
  }
}

class _DelayedPlaybackWrite extends FakePlaybackWrite {
  _DelayedPlaybackWrite({this.queueGate, this.onQueueEnter});

  final Completer<void>? queueGate;
  final void Function()? onQueueEnter;
  int queueAttempts = 0;

  @override
  Future<({bool startedPlayback})> queue(
    List<int> trackIds, {
    required bool next,
  }) async {
    queueAttempts++;
    onQueueEnter?.call();
    if (queueGate != null) await queueGate!.future;
    return super.queue(trackIds, next: next);
  }
}

class _LateErrorWriteTool extends WriteTool {
  const _LateErrorWriteTool(this.pending);

  final Completer<ToolOutcome> pending;

  @override
  String get name => 'queue_tracks';

  @override
  String get description => 'late error write';

  @override
  AiToolGroup get group => AiToolGroup.queueEdit;

  @override
  Map<String, Object?> get parameters => const {'type': 'object'};

  @override
  Future<WritePlan> plan(Map<String, Object?> args, ToolEnv env) async =>
      const WritePlan.refuse('unused');

  @override
  Future<ToolOutcome> run(Map<String, Object?> args, ToolEnv env) =>
      pending.future;
}

/// Real [RemoveFromQueueTool] whose plan waits on [gate] and exposes the
/// `env.cancelled` callback, so a test can hold it past the tool timeout.
class _GatedRemove extends RemoveFromQueueTool {
  const _GatedRemove(this.gate, this.onPlan);

  final Completer<void> gate;
  final void Function(bool Function() cancelled) onPlan;

  @override
  Future<WritePlan> plan(Map<String, Object?> args, ToolEnv env) async {
    onPlan(env.cancelled);
    await gate.future;
    return super.plan(args, env);
  }
}

class _ScriptedWriteTool extends WriteTool {
  _ScriptedWriteTool(this._next);

  final Future<ToolOutcome> Function() _next;

  @override
  String get name => 'queue_tracks';

  @override
  String get description => 'scripted write';

  @override
  AiToolGroup get group => AiToolGroup.queueEdit;

  @override
  Map<String, Object?> get parameters => const {'type': 'object'};

  @override
  Future<WritePlan> plan(Map<String, Object?> args, ToolEnv env) async =>
      const WritePlan.refuse('unused');

  @override
  Future<ToolOutcome> run(Map<String, Object?> args, ToolEnv env) => _next();
}

void main() {
  late Rig rig;
  tearDown(() => rig.dispose());

  test('write whose plan outlives the timeout never mutates', () async {
    final planStarted = Completer<void>();
    final planGate = Completer<void>();
    bool Function()? cancelled;
    final pw = FakePlaybackWrite();

    rig = await Rig.create(
      permission: AiPermission.auto,
      tools: [_ObservingQueueTracks((c) => cancelled = c)],
      script: [
        replies(
          '',
          calls: [
            toolCall('queue_tracks', {
              'trackIds': [1, 2],
            }),
            toolCall('queue_tracks', {
              'trackIds': [3],
            }),
          ],
        ),
        replies('never'),
      ],
    );
    rig.env.toolEnv = fakeEnv(
      library: _DelayedLibrary(
        playableGate: planGate,
        onPlayableEnter: () {
          if (!planStarted.isCompleted) planStarted.complete();
        },
      ),
      playbackWrite: pw,
    );
    rig.driver = rig.newDriver(
      toolTimeout: const Duration(milliseconds: 50),
      writeGrace: const Duration(milliseconds: 500),
    );

    final started = await rig.driver.send([const TextPart('go')]);
    await planStarted.future;
    await until(() => cancelled!(), what: 'tool timeout fires');
    planGate.complete();
    await (started as DriverStarted).done;

    expect(pw.queued, isEmpty);
    final cards = await rig.cards();
    expect(cardStates(cards), ['queue_tracks:error', 'queue_tracks:skipped']);
    expect(resultText(cards[0]), writeTimedOutBeforeChangeText);
    expect(resultText(cards[1]), writeStillRunningText);
    expect(rig.runner.runs, 1);
    expect(rig.driver.turnState, TurnState.idle);
    expect(rig.driver.lastView, isNull);
    expect(rig.errors, isEmpty);
  });

  test('write that settles in grace is recorded as done', () async {
    final executeStarted = Completer<void>();
    final executeGate = Completer<void>();
    bool Function()? cancelled;
    final pw = _DelayedPlaybackWrite(
      queueGate: executeGate,
      onQueueEnter: () {
        if (!executeStarted.isCompleted) executeStarted.complete();
      },
    );

    rig = await Rig.create(
      permission: AiPermission.auto,
      tools: [_ObservingQueueTracks((c) => cancelled = c)],
      script: [
        replies(
          '',
          calls: [
            toolCall('queue_tracks', {
              'trackIds': [1, 2],
            }),
            toolCall('queue_tracks', {
              'trackIds': [3],
            }),
          ],
        ),
        replies('never'),
      ],
    );
    rig.env.toolEnv = fakeEnv(playbackWrite: pw);
    rig.driver = rig.newDriver(
      toolTimeout: const Duration(milliseconds: 50),
      writeGrace: const Duration(milliseconds: 500),
    );

    final started = await rig.driver.send([const TextPart('go')]);
    await executeStarted.future;
    await until(() => cancelled!(), what: 'tool timeout fires');
    executeGate.complete();
    await (started as DriverStarted).done;

    expect(pw.queued, hasLength(1));
    expect(pw.queued.single.ids, [1, 2]);
    final cards = await rig.cards();
    expect(cardStates(cards), ['queue_tracks:done', 'queue_tracks:skipped']);
    final donePart = cards[0].parts.whereType<DonePart>().single;
    expect(donePart.added.map((t) => t.trackId), [1, 2]);
    final usage = TurnItemUsage.fromParts([
      for (final m in await rig.rows()) ...m.parts,
    ]);
    expect(usage.added, 2);
    expect(resultText(cards[1]), writeStillRunningText);
    expect(rig.runner.runs, 1);
    expect(rig.driver.turnState, TurnState.idle);
    expect(rig.driver.lastView, isNull);
    expect(rig.errors, isEmpty);
  });

  test('write still running after grace ends the turn', () async {
    final pw = FakePlaybackWrite();

    rig = await Rig.create(
      permission: AiPermission.auto,
      tools: [const QueueTracksTool()],
      script: [
        replies(
          '',
          calls: [
            toolCall('queue_tracks', {
              'trackIds': [1],
            }),
            toolCall('queue_tracks', {
              'trackIds': [2],
            }),
          ],
        ),
        replies('never'),
      ],
    );
    rig.env.toolEnv = fakeEnv(
      library: _DelayedLibrary(playableGate: Completer<void>()),
      playbackWrite: pw,
    );
    rig.driver = rig.newDriver(
      toolTimeout: const Duration(milliseconds: 50),
      writeGrace: const Duration(milliseconds: 50),
    );

    await rig.send('go');

    final cards = await rig.cards();
    expect(cardStates(cards), ['queue_tracks:unknown', 'queue_tracks:skipped']);
    expect(resultText(cards[0]), writeTimedOutText);
    expect(resultText(cards[1]), writeStillRunningText);
    expect(pw.queued, isEmpty);
    expect(rig.runner.runs, 1);
    expect(rig.driver.lastView?.card, isNot(ChatCardKind.limitReached));
    expect(rig.driver.lastView, isNull);
    expect(rig.driver.turnState, TurnState.idle);
    expect(rig.errors, isEmpty);
  });

  test('late failure after grace is reported, not unhandled', () async {
    final pending = Completer<ToolOutcome>();

    rig = await Rig.create(
      permission: AiPermission.auto,
      tools: [_LateErrorWriteTool(pending)],
      script: [
        replies('', calls: [toolCall('queue_tracks')]),
        replies('never'),
      ],
    );
    rig.driver = rig.newDriver(
      toolTimeout: const Duration(milliseconds: 50),
      writeGrace: const Duration(milliseconds: 50),
    );

    await rig.send('go');
    expect((await rig.cards()).single.state, AiMessageState.unknown);
    expect(rig.errors, isEmpty);

    pending.completeError(StateError('late boom'));
    await pumpEventQueue();

    expect(rig.errors, [isA<StateError>()]);
  });

  test('stop during grace', () async {
    final executeStarted = Completer<void>();
    bool Function()? cancelled;
    final pw = _DelayedPlaybackWrite(
      queueGate: Completer<void>(),
      onQueueEnter: () {
        if (!executeStarted.isCompleted) executeStarted.complete();
      },
    );

    rig = await Rig.create(
      permission: AiPermission.auto,
      tools: [_ObservingQueueTracks((c) => cancelled = c)],
      script: [
        replies(
          '',
          calls: [
            toolCall('queue_tracks', {
              'trackIds': [1],
            }),
            toolCall('queue_tracks', {
              'trackIds': [2],
            }),
          ],
        ),
        replies('never'),
      ],
    );
    rig.env.toolEnv = fakeEnv(playbackWrite: pw);
    rig.driver = rig.newDriver(
      toolTimeout: const Duration(milliseconds: 50),
      writeGrace: const Duration(milliseconds: 400),
    );

    final started = await rig.driver.send([const TextPart('go')]);
    final flight = (started as DriverStarted).done;
    var flightDone = false;
    unawaited(flight.whenComplete(() => flightDone = true));

    await executeStarted.future;
    await until(() => cancelled!(), what: 'tool timeout fires');

    // Prove the original flight is still active in grace before Stop runs.
    expect(flightDone, isFalse);
    expect(rig.driver.inFlight, isNotNull);
    expect(rig.driver.turnState, TurnState.runningTools);
    expect(rig.runner.cancels, 0);

    await rig.driver.stop();

    // Check terminal state immediately when stop() returns, without awaiting
    // the flight separately.
    expect(rig.runner.cancels, greaterThan(0));
    expect(flightDone, isTrue);
    expect(rig.driver.inFlight, isNull);
    expect(rig.driver.turnState, TurnState.idle);
    expect(pw.queueAttempts, 1);
    expect(pw.queued, isEmpty);
    final cards = await rig.cards();
    expect(cardStates(cards), ['queue_tracks:unknown', 'queue_tracks:skipped']);
    expect(resultText(cards[0]), writeTimedOutText);
    expect(resultText(cards[1]), writeStillRunningText);
    expect(rig.runner.runs, 1);
    expect(rig.errors, isEmpty);
  });

  test(
    'releasing an old hung plan after a new send resets the shared stop flag '
    'never mutates',
    () async {
      final oldPlanStarted = Completer<void>();
      final oldPlanGate = Completer<void>();
      final oldRunDone = Completer<ToolOutcome>();
      final pw = FakePlaybackWrite();

      rig = await Rig.create(
        permission: AiPermission.auto,
        tools: [
          _CompletingQueueTracks((outcome) {
            if (!oldRunDone.isCompleted) oldRunDone.complete(outcome);
          }),
        ],
        script: [
          replies(
            '',
            calls: [
              toolCall('queue_tracks', {
                'trackIds': [1],
              }),
            ],
          ),
          replies('second turn ok'),
        ],
      );
      rig.env.toolEnv = fakeEnv(
        library: _DelayedLibrary(
          playableGate: oldPlanGate,
          onPlayableEnter: () {
            if (!oldPlanStarted.isCompleted) oldPlanStarted.complete();
          },
        ),
        playbackWrite: pw,
      );
      rig.driver = rig.newDriver(
        toolTimeout: const Duration(milliseconds: 50),
        writeGrace: const Duration(milliseconds: 50),
      );

      await rig.send('first turn');
      expect(oldPlanStarted.isCompleted, isTrue);
      expect(cardStates(await rig.cards()), ['queue_tracks:unknown']);
      expect(pw.queued, isEmpty);

      // A new send reserves the gate and resets ctx.stopRequested = false.
      await rig.send('second turn');
      expect(rig.runner.runs, 2);
      expect(rig.driver.turnState, TurnState.idle);

      // Now release the old turn's hung plan: its own latched timeout flag
      // must still block execute(). Await the old run's completion instead of
      // draining a fixed number of event turns.
      oldPlanGate.complete();
      final lateOutcome = await oldRunDone.future;

      expect(lateOutcome.isError, isTrue);
      expect(lateOutcome.text, writeCancelledText);
      expect(pw.queued, isEmpty);
      expect(rig.errors, isEmpty);
    },
  );

  test('Stop while a write is still checking never mutates', () async {
    final planStarted = Completer<void>();
    final planGate = Completer<void>();
    final pw = FakePlaybackWrite();

    rig = await Rig.create(
      permission: AiPermission.auto,
      tools: [const QueueTracksTool()],
      script: [
        replies(
          '',
          calls: [
            toolCall('queue_tracks', {
              'trackIds': [1, 2],
            }),
            toolCall('queue_tracks', {
              'trackIds': [3],
            }),
          ],
        ),
        replies('never'),
      ],
    );
    rig.env.toolEnv = fakeEnv(
      library: _DelayedLibrary(
        playableGate: planGate,
        onPlayableEnter: () {
          if (!planStarted.isCompleted) planStarted.complete();
        },
      ),
      playbackWrite: pw,
    );

    final started = await rig.driver.send([const TextPart('go')]);
    await planStarted.future;
    final stopping = rig.driver.stop();
    planGate.complete();
    await stopping;
    await (started as DriverStarted).done;

    expect(pw.queued, isEmpty);
    final cards = await rig.cards();
    expect(cardStates(cards), ['queue_tracks:error', 'queue_tracks:skipped']);
    expect(resultText(cards[0]), writeStoppedBeforeChangeText);
    expect(resultText(cards[1]), stoppedByUserText);
    expect(rig.runner.runs, 1);
    expect(rig.driver.turnState, TurnState.idle);
    expect(rig.errors, isEmpty);
  });

  test('Stop while a write is already writing lets it finish', () async {
    final executeStarted = Completer<void>();
    final executeGate = Completer<void>();
    final pw = _DelayedPlaybackWrite(
      queueGate: executeGate,
      onQueueEnter: () {
        if (!executeStarted.isCompleted) executeStarted.complete();
      },
    );

    rig = await Rig.create(
      permission: AiPermission.auto,
      tools: [const QueueTracksTool()],
      script: [
        replies(
          '',
          calls: [
            toolCall('queue_tracks', {
              'trackIds': [1, 2],
            }),
            toolCall('queue_tracks', {
              'trackIds': [3],
            }),
          ],
        ),
        replies('never'),
      ],
    );
    rig.env.toolEnv = fakeEnv(playbackWrite: pw);

    final started = await rig.driver.send([const TextPart('go')]);
    await executeStarted.future;
    final stopping = rig.driver.stop();
    executeGate.complete();
    await stopping;
    await (started as DriverStarted).done;

    expect(pw.queued, hasLength(1));
    expect(pw.queued.single.ids, [1, 2]);
    final cards = await rig.cards();
    expect(cardStates(cards), ['queue_tracks:done', 'queue_tracks:skipped']);
    expect(
      cards[0].parts.whereType<DonePart>().single.added.map((t) => t.trackId),
      [1, 2],
    );
    expect(resultText(cards[1]), stoppedByUserText);
    expect(rig.runner.runs, 1);
    expect(rig.driver.turnState, TurnState.idle);
    expect(rig.errors, isEmpty);
  });

  test('Stop then timeout keeps the stop wording', () async {
    final planStarted = Completer<void>();
    final planGate = Completer<void>();
    final pw = FakePlaybackWrite();

    rig = await Rig.create(
      permission: AiPermission.auto,
      tools: [const QueueTracksTool()],
      script: [
        replies(
          '',
          calls: [
            toolCall('queue_tracks', {
              'trackIds': [1, 2],
            }),
          ],
        ),
        replies('never'),
      ],
    );
    rig.env.toolEnv = fakeEnv(
      library: _DelayedLibrary(
        playableGate: planGate,
        onPlayableEnter: () {
          if (!planStarted.isCompleted) planStarted.complete();
        },
      ),
      playbackWrite: pw,
    );
    rig.driver = rig.newDriver(
      toolTimeout: const Duration(milliseconds: 50),
      writeGrace: const Duration(seconds: 2),
    );

    final started = await rig.driver.send([const TextPart('go')]);
    await planStarted.future;
    final stopping = rig.driver.stop();
    // Let the tool timeout fire after the stop, then release the plan.
    // reuse-ok: test-real-sleep: negative-past-interval: the real 50 ms tool timeout must fire after the stop; no hook observes it (the cancel flag is already true from the stop)
    await Future<void>.delayed(const Duration(milliseconds: 200));
    planGate.complete();
    await stopping;
    await (started as DriverStarted).done;

    expect(pw.queued, isEmpty);
    final cards = await rig.cards();
    expect(cardStates(cards), ['queue_tracks:error']);
    expect(resultText(cards[0]), writeStoppedBeforeChangeText);
    expect(rig.errors, isEmpty);
  });

  test(
    'timed-out write that settles in grace with the limit ends as limit',
    () async {
      final gate = Completer<void>();
      bool Function()? cancelled;

      rig = await Rig.create(
        permission: AiPermission.auto,
        tools: [_GatedRemove(gate, (c) => cancelled = c), FakeTool('read_a')],
        script: [
          replies(
            '',
            calls: [
              toolCall('remove_from_queue', {
                'entryIds': [for (var i = 1; i <= 51; i++) i],
              }),
              toolCall('read_a'),
            ],
          ),
          replies('never'),
        ],
      );
      rig.driver = rig.newDriver(
        toolTimeout: const Duration(milliseconds: 50),
        writeGrace: const Duration(seconds: 2),
      );

      final started = await rig.driver.send([const TextPart('go')]);
      await until(
        () => cancelled != null && cancelled!(),
        what: 'timeout fires',
      );
      gate.complete();
      await (started as DriverStarted).done;

      final cards = await rig.cards();
      expect(cardStates(cards), ['remove_from_queue:error', 'read_a:skipped']);
      expect(
        cards[0].parts.whereType<ErrorPart>().single.code,
        limitReachedCode,
      );
      expect(resultText(cards[1]), limitSkippedText);
      expect(rig.tool('read_a').runs, isEmpty);
      expect(rig.driver.lastView?.card, ChatCardKind.limitReached);
      expect(rig.runner.runs, 1);
      expect(rig.errors, isEmpty);
    },
  );

  test('detached timed-out write blocks new writes (read before runs; batch '
      'halts so later reads are skipped too) until the old write settles', () async {
    final pending = Completer<ToolOutcome>();
    final secondWrite = FakeTool(
      'write_b',
      risk: ToolRisk.write,
      group: AiToolGroup.queueEdit,
    );
    final readBefore = FakeTool('read_a');
    final readAfter = FakeTool('read_b');

    rig = await Rig.create(
      permission: AiPermission.auto,
      tools: [_LateErrorWriteTool(pending), secondWrite, readBefore, readAfter],
      script: [
        // Turn 1 round 1: queue_tracks times out past grace and stays pending.
        replies('', calls: [toolCall('queue_tracks')]),
        // Retry round 2: read_a before the blocked write runs; write_b hits the
        // guard and halts the batch, so read_b after it is skipped too.
        replies(
          '',
          calls: [toolCall('read_a'), toolCall('write_b'), toolCall('read_b')],
        ),
        // Retry round 3 after old future settles: new write now runs.
        replies('', calls: [toolCall('write_b')]),
        replies('all done'),
      ],
    );
    rig.driver = rig.newDriver(
      toolTimeout: const Duration(milliseconds: 50),
      writeGrace: const Duration(milliseconds: 50),
    );

    await rig.send('go');
    expect(cardStates(await rig.cards()), ['queue_tracks:unknown']);
    expect(rig.driver.turnState, TurnState.idle);

    // Retry while the detached write future is still pending: read_a runs,
    // write_b is skipped with writeStillRunningText and halts so read_b is
    // skipped too.
    await ((await rig.driver.retry()) as DriverStarted).done;
    expect(readBefore.runs, hasLength(1));
    expect(secondWrite.runs, isEmpty);
    expect(readAfter.runs, isEmpty);
    final mid = await rig.cards();
    expect(cardStates(mid), [
      'queue_tracks:unknown',
      'read_a:done',
      'write_b:skipped',
      'read_b:skipped',
    ]);
    expect(resultText(mid[2]), writeStillRunningText);
    expect(resultText(mid[3]), writeStillRunningText);
    expect(rig.driver.turnState, TurnState.idle);

    // Once the old future settles, the tracker clears and a new write runs.
    pending.complete(const ToolOutcome.ok('{}'));
    await pumpEventQueue();

    await ((await rig.driver.retry()) as DriverStarted).done;
    expect(secondWrite.runs, hasLength(1));
    expect(cardStates(await rig.cards()), [
      'queue_tracks:unknown',
      'read_a:done',
      'write_b:skipped',
      'read_b:skipped',
      'write_b:done',
    ]);
    expect(rig.runner.runs, 4);
    expect(rig.errors, isEmpty);
  });

  test(
    'app-scoped detached-write tracker survives dispose across conversations '
    'A -> B -> A and releases on both late success and late error',
    () async {
      var pending = Completer<ToolOutcome>();
      final secondWrite = FakeTool(
        'write_b',
        risk: ToolRisk.write,
        group: AiToolGroup.queueEdit,
      );
      final readBefore = FakeTool('read_a');
      final readAfter = FakeTool('read_b');
      final hangingWrite = _ScriptedWriteTool(() => pending.future);

      rig = await Rig.create(
        permission: AiPermission.auto,
        tools: [hangingWrite, secondWrite, readBefore, readAfter],
        script: [
          // 1. Conv A: hanging write times out past grace.
          replies('', calls: [toolCall('queue_tracks')]),
          // 2. Conv B while held: read_a runs, write_b blocked, read_b skipped.
          replies(
            '',
            calls: [
              toolCall('read_a'),
              toolCall('write_b'),
              toolCall('read_b'),
            ],
          ),
          // 3. Conv A reopened while still held: write_b still refused.
          replies('', calls: [toolCall('write_b')]),
          // 4. Conv A after late success: write_b succeeds.
          replies('', calls: [toolCall('write_b')]),
          replies('a done'),
          // 5. Conv A: second hanging write times out past grace.
          replies('', calls: [toolCall('queue_tracks')]),
          // 6. Conv B while second held: write_b refused.
          replies('', calls: [toolCall('write_b')]),
          // 7. Conv B after late error: write_b succeeds.
          replies('', calls: [toolCall('write_b')]),
          replies('b done'),
        ],
      );
      final convB = await rig.store.create(
        title: 'Chat B',
        permission: AiPermission.auto,
        installId: 'plug',
        installGeneration: 1,
        model: 'm1',
      );
      Future<List<AiMessage>> cardsOf(int convId) async => [
        for (final m in await rig.store.messages(convId, limit: 1000))
          if (m.message.role == AiMessageRole.tool) m.message,
      ];

      // Conversation A: trigger detached write, then dispose driver A.
      await rig.driver.dispose();
      rig.driver = rig.newDriver(
        toolTimeout: const Duration(milliseconds: 50),
        writeGrace: const Duration(milliseconds: 50),
      );
      await rig.send('go A');
      expect(cardStates(await rig.cards()), ['queue_tracks:unknown']);
      expect(rig.env.detachedWrites.count, 1);
      await rig.driver.dispose();
      // Dispose drops subscriptions only; detached write stays tracked.
      expect(rig.env.detachedWrites.count, 1);

      // Switch to Conversation B: read before blocked write runs; write_b
      // blocked; read_b after it skipped because batch halts.
      final driverB1 = rig.newDriver(
        conversationId: convB.id,
        toolTimeout: const Duration(milliseconds: 50),
        writeGrace: const Duration(milliseconds: 50),
      );
      await ((await driverB1.send([
        const TextPart('go B'),
      ])) as DriverStarted).done;
      expect(readBefore.runs, hasLength(1));
      expect(secondWrite.runs, isEmpty);
      expect(readAfter.runs, isEmpty);
      final b1Cards = await cardsOf(convB.id);
      expect(cardStates(b1Cards), [
        'read_a:done',
        'write_b:skipped',
        'read_b:skipped',
      ]);
      expect(resultText(b1Cards[1]), writeStillRunningText);
      expect(resultText(b1Cards[2]), writeStillRunningText);
      await driverB1.dispose();

      // Return to Conversation A (fresh driver): write still refused.
      final driverA2 = rig.newDriver(
        toolTimeout: const Duration(milliseconds: 50),
        writeGrace: const Duration(milliseconds: 50),
      );
      await ((await driverA2.retry()) as DriverStarted).done;
      expect(secondWrite.runs, isEmpty);
      expect(cardStates(await rig.cards()), [
        'queue_tracks:unknown',
        'write_b:skipped',
      ]);

      // Late success releases the tracker even though driver A1 was disposed.
      pending.complete(const ToolOutcome.ok('{}'));
      await pumpEventQueue();
      expect(rig.env.detachedWrites.count, 0);

      await ((await driverA2.retry()) as DriverStarted).done;
      expect(secondWrite.runs, hasLength(1));
      expect(rig.errors, isEmpty);

      // Second detached write in A, then dispose A and switch to B.
      pending = Completer<ToolOutcome>();
      await ((await driverA2.send([
        const TextPart('go A 2'),
      ])) as DriverStarted).done;
      expect(rig.env.detachedWrites.count, 1);
      await driverA2.dispose();

      final driverB2 = rig.newDriver(
        conversationId: convB.id,
        toolTimeout: const Duration(milliseconds: 50),
        writeGrace: const Duration(milliseconds: 50),
      );
      await ((await driverB2.retry()) as DriverStarted).done;
      expect(secondWrite.runs, hasLength(1));

      // Late error releases the tracker and reports the error cleanly.
      pending.completeError(StateError('late detached failure'));
      await pumpEventQueue();
      expect(rig.env.detachedWrites.count, 0);
      expect(rig.errors, hasLength(1));

      await ((await driverB2.retry()) as DriverStarted).done;
      expect(secondWrite.runs, hasLength(2));
      await driverB2.dispose();
    },
  );
}
