import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/conversation_store.dart';
import 'package:hilody/src/ai/data/loop_store_adapter.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/card_results.dart';
import 'package:hilody/src/ai/domain/loop/loop_driver.dart';
import 'package:hilody/src/ai/domain/loop/loop_ports.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/domain/permission.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool.dart';
import 'package:hilody/src/ai/domain/tools/item_caps.dart';
import 'package:hilody/src/ai/domain/tools/tool_env.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import 'loop_fixtures.dart';

class _HookedLoopStore extends LoopStoreAdapter {
  _HookedLoopStore(super.store);

  Future<bool> Function(int messageId, AiPart part)? onPutRunningPart;
  Future<CallStart> Function(int messageId, bool write)? onStartCall;

  @override
  Future<bool> putRunningPart(int messageId, AiPart part) =>
      onPutRunningPart != null
      ? onPutRunningPart!(messageId, part)
      : super.putRunningPart(messageId, part);

  @override
  Future<CallStart> startCall(int messageId, {required bool write}) =>
      onStartCall != null
      ? onStartCall!(messageId, write)
      : super.startCall(messageId, write: write);
}

const _startSent = ToolSent(
  state: SentState.started,
  installId: 'src.yt',
  source: 'YouTube',
  runs: [
    SentRun(
      script: 'music.search',
      fields: [SentField(label: 'query', value: 'shape of you')],
    ),
  ],
);

const _finalSent = ToolSent(
  state: SentState.finished,
  installId: 'src.yt',
  source: 'YouTube',
  hosts: ['music.youtube.com'],
  runs: [
    SentRun(
      script: 'music.search',
      fields: [SentField(label: 'query', value: 'shape of you')],
    ),
  ],
  handles: {'a1.0': SentHandle(kind: 'album', value: 'alb_1', title: 'Divide')},
);

void main() {
  group('ToolBatch sent record and 09-09 reporting', () {
    late Rig rig;
    tearDown(() => rig.dispose());

    test('ok with sent replaces start record with final SentPart', () async {
      SentPart? whileRunning;
      late FakeTool src;
      src = FakeTool(
        'search_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          await env.recordSent(_startSent);
          final card = (await rig.cards()).single;
          whileRunning = card.parts.whereType<SentPart>().single;
          return const ToolOutcome.ok('{"items":[]}', sent: _finalSent);
        },
      );
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [src],
        script: [
          replies(
            '',
            calls: [
              toolCall('search_source', {'tag': 'q'}),
            ],
          ),
          replies('done'),
        ],
      );

      await rig.send('find');

      expect(whileRunning?.state, SentState.started);
      expect(whileRunning?.runs, _startSent.runs);
      final card = (await rig.cards()).single;
      expect(card.state, AiMessageState.done);
      final sent = card.parts.whereType<SentPart>().single;
      expect(sent.state, SentState.finished);
      expect(sent.hosts, ['music.youtube.com']);
      expect(sent.handles, _finalSent.handles);
    });

    test('the pages a search found are stored on its row', () async {
      const source = WebSource(id: 'w1', title: 'A', url: 'https://a.example/');
      final tool = FakeTool(
        'find_pages',
        group: AiToolGroup.librarySearch,
        onRun: (args, env) async => const ToolOutcome.ok(
          '{}',
          sources: ToolWebSources(provider: 'Tavily', sources: [source]),
        ),
      );
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [tool],
        script: [
          replies('', calls: [toolCall('find_pages')]),
          replies('done'),
        ],
      );

      await rig.send('find');

      final card = (await rig.cards()).single;
      final part = card.parts.whereType<WebSourcesPart>().single;
      expect(
        part,
        WebSourcesPart(
          callId: card.parts.whereType<ToolCallPart>().single.id,
          provider: 'Tavily',
          sources: const [source],
        ),
      );
    });

    test('error with sent stores final SentPart on error row', () async {
      final src = FakeTool(
        'search_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          await env.recordSent(_startSent);
          return const ToolOutcome.error(
            'rate limited',
            sent: ToolSent(
              state: SentState.finished,
              installId: 'src.yt',
              source: 'YouTube',
              hosts: ['music.youtube.com'],
              runs: [SentRun(script: 'music.search')],
              rateLimited: true,
            ),
          );
        },
      );
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [src],
        script: [
          replies('', calls: [toolCall('search_source')]),
          replies('sorry'),
        ],
      );

      await rig.send('find');

      final card = (await rig.cards()).single;
      expect(card.state, AiMessageState.error);
      final sent = card.parts.whereType<SentPart>().single;
      expect(sent.state, SentState.finished);
      expect(sent.rateLimited, isTrue);
    });

    test('refusals (tool refusal, schema error, gate groupOff) store SentPart(nothing)', () async {
      final refused = FakeTool(
        'refused_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async => const ToolOutcome.error(
          'source locked',
          sent: ToolSent.nothing(installId: 'src.yt', source: 'YouTube'),
        ),
      );
      final schemaBad = FakeTool(
        'schema_source',
        group: AiToolGroup.onlineSources,
      );
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [refused, schemaBad],
        script: [
          replies(
            '',
            calls: [
              toolCall('refused_source'),
              toolCall('schema_source', {'tag': 123}),
            ],
          ),
          replies('ok'),
        ],
      );

      await rig.send('go');

      final cards = await rig.cards();
      expect(cards, hasLength(2));
      final s0 = cards[0].parts.whereType<SentPart>().single;
      expect(s0.state, SentState.nothing);
      expect(s0.installId, 'src.yt');
      expect(s0.source, 'YouTube');

      // Schema error: model mistake, no crash report, SentPart(nothing).
      final s1 = cards[1].parts.whereType<SentPart>().single;
      expect(s1.state, SentState.nothing);
      expect(resultText(cards[1]), startsWith('invalid arguments:'));
      expect(rig.errors, isEmpty);

      // Gate refusal (group turned off after round commit): skipped + SentPart(nothing).
      await rig.seedRound(['refused_source']);
      rig.env.current = LoopSettings(
        groupEnabled: (g) => g != AiToolGroup.onlineSources,
      );
      rig.runner.script.add(replies('after'));
      await ((await rig.driver.retry()) as DriverStarted).done;
      final gateCard = (await rig.cards()).last;
      expect(gateCard.state, AiMessageState.skipped);
      expect(
        gateCard.parts.whereType<SentPart>().single.state,
        SentState.nothing,
      );
    });

    test('tool that calls recordSent then times out leaves error row with start record', () async {
      final neverDone = Completer<ToolOutcome>();
      final recorded = Completer<void>();
      final src = FakeTool(
        'slow_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          await env.recordSent(_startSent);
          recorded.complete();
          return neverDone.future;
        },
      );
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [src],
        script: [
          replies('', calls: [toolCall('slow_source')]),
          replies('timed out'),
        ],
      );
      await rig.driver.dispose();
      rig.driver = rig.newDriver(toolTimeout: const Duration(milliseconds: 20));

      await rig.send('slow');
      await recorded.future;

      final card = (await rig.cards()).single;
      expect(card.state, AiMessageState.error);
      final sent = card.parts.whereType<SentPart>().single;
      expect(sent.state, SentState.started);
      expect(sent.installId, 'src.yt');
      expect(sent.runs, _startSent.runs);
    });

    test('tool that calls recordSent then throws keeps start record and reports error with stack', () async {
      final reported = <(Object, StackTrace)>[];
      final src = FakeTool(
        'boom_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          await env.recordSent(_startSent);
          throw StateError('/secret/db/path failed');
        },
      );
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [src],
        script: [
          replies('', calls: [toolCall('boom_source')]),
          replies('recovered'),
        ],
      );
      await rig.driver.dispose();
      rig.driver = LoopDriver(
        conversationId: rig.conv.id,
        store: LoopStoreAdapter(rig.store),
        runner: rig.runner,
        env: rig.env,
        now: () => rig.clock(),
        newBoundary: () => 'kfixedbound',
        onInternalError: (e, s) => reported.add((e, s)),
      );

      await rig.send('boom');

      final card = (await rig.cards()).single;
      expect(card.state, AiMessageState.error);
      expect(resultText(card), 'tool failed');
      expect(resultText(card), isNot(contains('/secret/db/path')));
      final sent = card.parts.whereType<SentPart>().single;
      expect(sent.state, SentState.started);
      expect(sent.runs, _startSent.runs);

      expect(reported, hasLength(1));
      expect(reported.single.$1, isA<StateError>());
      expect(reported.single.$2.toString(), contains('tool_batch_sent_test'));
    });

    test('non-source tool without recordSent stores no SentPart', () async {
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [FakeTool('read_a')],
        script: [
          replies('', calls: [toolCall('read_a')]),
          replies('ok'),
        ],
      );

      await rig.send('hi');

      final card = (await rig.cards()).single;
      expect(card.state, AiMessageState.done);
      expect(card.parts.whereType<SentPart>(), isEmpty);
    });

    test('09-09: throwing non-source tool reports error + stack and returns tool failed', () async {
      final reported = <(Object, StackTrace)>[];
      final bad = FakeTool(
        'read_boom',
        onRun: (args, env) async => throw StateError('internal sql detail'),
      );
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [bad],
        script: [
          replies('', calls: [toolCall('read_boom')]),
          replies('sorry'),
        ],
      );
      await rig.driver.dispose();
      rig.driver = LoopDriver(
        conversationId: rig.conv.id,
        store: LoopStoreAdapter(rig.store),
        runner: rig.runner,
        env: rig.env,
        now: () => rig.clock(),
        newBoundary: () => 'kfixedbound',
        onInternalError: (e, s) => reported.add((e, s)),
      );

      await rig.send('go');

      final card = (await rig.cards()).single;
      expect(card.state, AiMessageState.error);
      expect(resultText(card), 'tool failed');
      expect(card.parts.whereType<SentPart>(), isEmpty);
      expect(reported, hasLength(1));
      expect(reported.single.$1, isA<StateError>());
      expect(reported.single.$2.toString(), contains('tool_batch_sent_test'));
    });

    test('sourceRefs reads handles across turns of the same conversation only and scopes by install', () async {
      SourceRefs? seenRefs;
      final src = FakeTool(
        'search_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          if (args['tag'] == 'second') {
            seenRefs = await env.sourceRefs();
            return const ToolOutcome.ok(
              '{"ok":true}',
              sent: ToolSent.nothing(installId: 'src.yt'),
            );
          }
          return const ToolOutcome.ok('{"items":[]}', sent: _finalSent);
        },
      );
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [src],
        script: [
          replies(
            '',
            calls: [
              toolCall('search_source', {'tag': 'first'}),
            ],
          ),
          replies('found'),
          replies(
            '',
            calls: [
              toolCall('search_source', {'tag': 'second'}),
            ],
          ),
          replies('browsed'),
        ],
      );

      // Seed a SentPart in a different conversation to verify isolation.
      final other = await rig.store.create(
        title: 'Other',
        permission: AiPermission.readOnly,
      );
      await rig.store.append(
        NewAiMessage(
          conversationId: other.id,
          role: AiMessageRole.tool,
          state: AiMessageState.done,
          parts: const [
            SentPart(
              callId: 'other-1',
              state: SentState.finished,
              installId: 'src.yt',
              handles: {'x9.0': SentHandle(kind: 'album', value: 'leaked_id')},
            ),
          ],
        ),
      );

      await rig.send('turn 1');
      await rig.send('turn 2');

      expect(seenRefs, isNotNull);
      expect(
        seenRefs!.resolve('src.yt', 'a1.0'),
        const SentHandle(kind: 'album', value: 'alb_1', title: 'Divide'),
      );
      expect(seenRefs!.resolve('src.other', 'a1.0'), isNull);
      expect(seenRefs!.resolve('src.yt', 'x9.0'), isNull);
    });
  });

  group('Round 1 fixes: start-record gating, merge, terminal records, cleanup', () {
    late Rig rig;
    tearDown(() => rig.dispose());

    test('Fix 1a: delayed first callback released after timeout yields zero runner invocations', () async {
      final queueGate = Completer<void>();
      final detachedFinished = Completer<void>();
      var runnerCalls = 0;
      bool? recordResult;

      final src = FakeTool(
        'slow_queue_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          try {
            await queueGate.future;
            final ok = await env.recordSent(_startSent);
            recordResult = ok;
            if (!ok || env.cancelled()) {
              return const ToolOutcome.error('cancelled');
            }
            runnerCalls++;
            return const ToolOutcome.ok('{"items":[]}', sent: _finalSent);
          } finally {
            if (!detachedFinished.isCompleted) detachedFinished.complete();
          }
        },
      );
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [src],
        script: [
          replies('', calls: [toolCall('slow_queue_source')]),
          replies('timed out'),
        ],
      );
      await rig.driver.dispose();
      rig.driver = rig.newDriver(toolTimeout: const Duration(milliseconds: 25));

      await rig.send('find');
      // Release the queued callback only after timeout has finalized the card.
      queueGate.complete();
      await detachedFinished.future;

      expect(recordResult, isFalse);
      expect(runnerCalls, 0);
      final card = (await rig.cards()).single;
      expect(card.state, AiMessageState.error);
      expect(card.parts.whereType<SentPart>().single.state, SentState.nothing);
    });

    test('Fix 1b: in-flight start write delayed across timeout rejects dispatch even if write commits', () async {
      final writeEntered = Completer<void>();
      final releaseWrite = Completer<void>();
      final detachedFinished = Completer<void>();
      var runnerCalls = 0;
      bool? recordResult;

      final src = FakeTool(
        'inflight_timeout_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          try {
            final ok = await env.recordSent(_startSent);
            recordResult = ok;
            if (!ok || env.cancelled()) {
              return const ToolOutcome.error('cancelled');
            }
            runnerCalls++;
            return const ToolOutcome.ok('{"items":[]}', sent: _finalSent);
          } finally {
            if (!detachedFinished.isCompleted) detachedFinished.complete();
          }
        },
      );
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [src],
        script: [
          replies('', calls: [toolCall('inflight_timeout_source')]),
          replies('timed out'),
        ],
      );
      final hooked = _HookedLoopStore(rig.store);
      hooked.onPutRunningPart = (id, part) async {
        if (!writeEntered.isCompleted) writeEntered.complete();
        await releaseWrite.future;
        // Simulate a write that committed before timeout's transition or returned true.
        return true;
      };
      await rig.driver.dispose();
      rig.driver = rig.newDriver(
        store: hooked,
        toolTimeout: const Duration(milliseconds: 25),
      );

      final sending = rig.send('find');
      await writeEntered.future;
      await sending;
      releaseWrite.complete();
      await detachedFinished.future;

      expect(recordResult, isFalse);
      expect(runnerCalls, 0);
      final card = (await rig.cards()).single;
      expect(card.state, AiMessageState.error);
      expect(card.parts.whereType<SentPart>().single.state, SentState.nothing);
    });

    test('Fix 1c: Stop during recordSent write rejects dispatch and leaves zero runner invocations', () async {
      final writeEntered = Completer<void>();
      final releaseWrite = Completer<void>();
      var runnerCalls = 0;
      bool? recordResult;

      final src = FakeTool(
        'stop_during_write_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          final ok = await env.recordSent(_startSent);
          recordResult = ok;
          if (!ok || env.cancelled()) {
            return const ToolOutcome.error('stopped', sent: ToolSent.nothing());
          }
          runnerCalls++;
          return const ToolOutcome.ok('{"items":[]}', sent: _finalSent);
        },
      );
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [src],
        script: [
          replies('', calls: [toolCall('stop_during_write_source')]),
          replies('never'),
        ],
      );
      final hooked = _HookedLoopStore(rig.store);
      hooked.onPutRunningPart = (id, part) async {
        writeEntered.complete();
        await releaseWrite.future;
        return rig.store.putRunningPart(id, part);
      };
      await rig.driver.dispose();
      rig.driver = rig.newDriver(store: hooked);

      final started = await rig.driver.send([const TextPart('go')]);
      await writeEntered.future;
      final stopping = rig.driver.stop();
      releaseWrite.complete();
      await stopping;
      await (started as DriverStarted).done;

      expect(recordResult, isFalse);
      expect(runnerCalls, 0);
      final card = (await rig.cards()).single;
      expect(card.state, AiMessageState.error);
      expect(card.parts.whereType<SentPart>().single.state, SentState.nothing);
    });

    test('Fix 1d: Stop during settings lookup or startCall prevents tool invocation', () async {
      var runnerCalls = 0;
      final src = FakeTool(
        'stop_before_run_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          runnerCalls++;
          return const ToolOutcome.ok('{"items":[]}', sent: _finalSent);
        },
      );
      // 1) Stop during ToolBatch._runOne settings() lookup.
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [src],
        script: [
          replies('', calls: [toolCall('stop_before_run_source')]),
          replies('never'),
        ],
      );
      var settingsCalls = 0;
      final settingsEntered = Completer<void>();
      final releaseSettings = Completer<void>();
      rig.env.onSettings = () async {
        settingsCalls++;
        // Call 1: _pump before model round, Call 2: ModelRound, Call 3: _pump
        // before RunTools, Call 4: ToolBatch._runOne.
        if (settingsCalls == 4) {
          settingsEntered.complete();
          await releaseSettings.future;
        }
      };
      final started0 = await rig.driver.send([const TextPart('go')]);
      await settingsEntered.future;
      final stopping0 = rig.driver.stop();
      releaseSettings.complete();
      await stopping0;
      await (started0 as DriverStarted).done;

      expect(runnerCalls, 0);
      final card0 = (await rig.cards()).single;
      expect(card0.state, AiMessageState.skipped);
      expect(card0.parts.whereType<SentPart>().single.state, SentState.nothing);
      await rig.dispose();

      // 2) Stop during ToolBatch._runOne startCall().
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [src],
        script: [
          replies('', calls: [toolCall('stop_before_run_source')]),
          replies('never'),
        ],
      );
      final startEntered = Completer<void>();
      final releaseStart = Completer<void>();
      final hooked = _HookedLoopStore(rig.store);
      hooked.onStartCall = (id, write) async {
        final res = await LoopStoreAdapter(rig.store)
            .startCall(id, write: write);
        startEntered.complete();
        await releaseStart.future;
        return res;
      };
      await rig.driver.dispose();
      rig.driver = rig.newDriver(store: hooked);

      final started = await rig.driver.send([const TextPart('go')]);
      await startEntered.future;
      final stopping = rig.driver.stop();
      releaseStart.complete();
      await stopping;
      await (started as DriverStarted).done;

      expect(runnerCalls, 0);
      final card = (await rig.cards()).single;
      expect(card.state, AiMessageState.error);
      expect(card.parts.whereType<SentPart>().single.state, SentState.nothing);
    });

    test('Fix 1e: forced false return from putRunningPart prevents dispatch and leaves no phantom start', () async {
      var runnerCalls = 0;
      bool? recordResult;
      final src = FakeTool(
        'false_write_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          final ok = await env.recordSent(_startSent);
          recordResult = ok;
          if (!ok) {
            return const ToolOutcome.error('could not record start');
          }
          runnerCalls++;
          return const ToolOutcome.ok('{"items":[]}', sent: _finalSent);
        },
      );
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [src],
        script: [
          replies('', calls: [toolCall('false_write_source')]),
          replies('ok'),
        ],
      );
      final hooked = _HookedLoopStore(rig.store);
      hooked.onPutRunningPart = (_, _) async => false;
      await rig.driver.dispose();
      rig.driver = rig.newDriver(store: hooked);

      await rig.send('find');

      expect(recordResult, isFalse);
      expect(runnerCalls, 0);
      final card = (await rig.cards()).single;
      expect(card.state, AiMessageState.error);
      final sent = card.parts.whereType<SentPart>().single;
      expect(sent.state, SentState.nothing);
      expect(TurnItemUsage.fromParts(card.parts).sourceRuns, 0);
    });

    test('Fix 1f: thrown putRunningPart prevents dispatch, leaves no phantom start on run 1, and keeps earlier committed run on run 2', () async {
      var run1Calls = 0;
      var run2Calls = 0;
      var putAttempt = 0;

      const start2 = ToolSent(
        state: SentState.started,
        installId: 'src.yt',
        source: 'YouTube',
        runs: [
          SentRun(
            script: 'music.search',
            fields: [SentField(label: 'query', value: 'shape of you')],
          ),
          SentRun(script: 'music.home'),
        ],
      );

      final failFirst = FakeTool(
        'throw_first_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          final ok = await env.recordSent(_startSent);
          if (!ok) return const ToolOutcome.error('not sent');
          run1Calls++;
          return const ToolOutcome.ok('{"items":[]}', sent: _finalSent);
        },
      );
      final failSecond = FakeTool(
        'throw_second_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          if (!await env.recordSent(_startSent)) {
            return const ToolOutcome.error('not sent');
          }
          run2Calls++;
          if (!await env.recordSent(start2)) {
            return const ToolOutcome.error('second not sent');
          }
          run2Calls++;
          return const ToolOutcome.ok('{"items":[]}', sent: _finalSent);
        },
      );

      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [failFirst, failSecond],
        script: [
          replies(
            '',
            calls: [
              toolCall('throw_first_source'),
              toolCall('throw_second_source'),
            ],
          ),
          replies('recovered'),
        ],
      );
      final hooked = _HookedLoopStore(rig.store);
      hooked.onPutRunningPart = (id, part) async {
        putAttempt++;
        if (putAttempt == 1 || putAttempt == 3) {
          throw StateError('transient sqlite busy');
        }
        return rig.store.putRunningPart(id, part);
      };
      await rig.driver.dispose();
      rig.driver = rig.newDriver(store: hooked);

      await rig.send('go');

      // First tool threw on first start write -> zero invocations, SentState.nothing, 0 budget.
      expect(run1Calls, 0);
      // Second tool committed run 1, threw on run 2 -> only run 1 ran, card retains run 1 only.
      expect(run2Calls, 1);

      final cards = await rig.cards();
      expect(cards, hasLength(2));
      final sent0 = cards[0].parts.whereType<SentPart>().single;
      expect(sent0.state, SentState.nothing);
      expect(TurnItemUsage.fromParts(cards[0].parts).sourceRuns, 0);

      final sent1 = cards[1].parts.whereType<SentPart>().single;
      expect(sent1.state, SentState.started);
      expect(sent1.runs, _startSent.runs);
      expect(TurnItemUsage.fromParts(cards[1].parts).sourceRuns, 1);
    });

    test('Fix 2: start followed by empty or smaller error outcome keeps committed start, runs, rateLimited, and counts usage', () async {
      TurnItemUsage? seenNext;
      const twoRunsStart = ToolSent(
        state: SentState.started,
        installId: 'src.yt',
        source: 'YouTube',
        runs: [
          SentRun(script: 'music.search'),
          SentRun(script: 'detail'),
        ],
      );
      final contradictory = FakeTool(
        'contradictory_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          expect(await env.recordSent(twoRunsStart), isTrue);
          return const ToolOutcome.error(
            'refused later',
            sent: ToolSent(state: SentState.nothing, rateLimited: true),
          );
        },
      );
      final observer = FakeTool(
        'check_usage_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          seenNext = await env.turnUsage();
          return const ToolOutcome.ok('{"ok":true}', sent: ToolSent.nothing());
        },
      );
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [contradictory, observer],
        script: [
          replies(
            '',
            calls: [
              toolCall('contradictory_source'),
              toolCall('check_usage_source'),
            ],
          ),
          replies('done'),
        ],
      );

      await rig.send('go');

      final cards = await rig.cards();
      final sent0 = cards[0].parts.whereType<SentPart>().single;
      expect(sent0.state, SentState.started);
      expect(sent0.installId, 'src.yt');
      expect(sent0.source, 'YouTube');
      expect(sent0.runs, twoRunsStart.runs);
      expect(sent0.rateLimited, isTrue);

      expect(seenNext, isNotNull);
      expect(seenNext!.sourceRuns, 2);
      expect(seenNext!.runsForSource('src.yt'), 2);
      expect(seenNext!.isSourceRateLimited('src.yt'), isTrue);
    });

    test('Fix 3a: malformed args and final-round refusal on a known source store SentPart(nothing)', () async {
      final src = FakeTool('search_source', group: AiToolGroup.onlineSources);
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [src],
        script: [
          // Round 1: malformed (non-JSON string) args -> terminal completeRound insert.
          (ctl) async => RunOk(
            jsonEncode({
              'finish': 'tool_calls',
              'text': '',
              'toolCalls': [
                {'name': 'search_source', 'args': '{bad json'},
              ],
              'provider': {'blob': 1},
            }),
            pluginVersion: '3',
          ),
          // Round 2 (final round when maxRounds = 1): final-round refusal -> terminal completeRound insert.
          replies('', calls: [toolCall('search_source')]),
        ],
      );
      rig.env.current = const LoopSettings(maxRounds: 1);

      await rig.send('go');

      final cards = await rig.cards();
      expect(cards, hasLength(2));
      expect(cards[0].state, AiMessageState.skipped);
      expect(
        cards[0].parts.whereType<SentPart>().single.state,
        SentState.nothing,
      );
      expect(cards[1].state, AiMessageState.skipped);
      expect(
        cards[1].parts.whereType<SentPart>().single.state,
        SentState.nothing,
      );
      expect(src.runs, isEmpty);
    });

    test('Fix 3b: Stop and new send while a source sibling waits behind a pending write add SentPart(nothing)', () async {
      final writeA = FakeTool(
        'write_a',
        risk: ToolRisk.write,
        group: AiToolGroup.queueEdit,
      );
      final src = FakeTool('search_source', group: AiToolGroup.onlineSources);

      // 1) Stop while waiting on write_a:pending with search_source:allowed sibling.
      rig = await Rig.create(
        permission: AiPermission.ask,
        tools: [writeA, src],
        script: [
          replies('', calls: [toolCall('write_a'), toolCall('search_source')]),
          replies('never'),
        ],
      );
      await rig.send('first');
      expect(rig.driver.turnState, TurnState.awaitingConfirm);

      await rig.driver.stop();
      final afterStop = await rig.cards();
      expect(cardStates(afterStop), [
        'write_a:skipped',
        'search_source:skipped',
      ]);
      expect(afterStop[0].parts.whereType<SentPart>(), isEmpty);
      expect(
        afterStop[1].parts.whereType<SentPart>().single.state,
        SentState.nothing,
      );

      // 2) New send while waiting on write_a:pending with search_source:allowed sibling.
      rig.runner.script
        ..clear()
        ..add(
          replies('', calls: [toolCall('write_a'), toolCall('search_source')]),
        )
        ..add(replies('fresh reply'));
      await rig.send('second');
      expect(rig.driver.turnState, TurnState.awaitingConfirm);

      await rig.send('new message');
      final allCards = await rig.cards();
      expect(allCards, hasLength(4));
      expect(allCards[3].state, AiMessageState.skipped);
      expect(
        allCards[3].parts.whereType<SentPart>().single.state,
        SentState.nothing,
      );
    });

    test('Fix 3c: restart recovery skips open source sibling with SentPart(nothing) while running->unknown keeps real start', () async {
      final src = FakeTool('search_source', group: AiToolGroup.onlineSources);
      rig = await Rig.create(permission: AiPermission.readOnly, tools: [src]);
      final seeded = await rig.seedRound(['search_source', 'search_source']);
      // Simulate card 0 started running and committed a start record before crash;
      // card 1 stayed allowed.
      await rig.store.transition(
        seeded[0].id,
        from: AiMessageState.allowed,
        to: AiMessageState.running,
      );
      final call0 = callOf(seeded[0])!;
      final realStart = _startSent.toPart(call0.id);
      expect(await rig.store.putRunningPart(seeded[0].id, realStart), isTrue);

      await rig.driver.dispose();
      rig.driver = rig.newDriver(recoveryPending: true);
      expect(await rig.driver.recoverAfterRestart(), isTrue);

      final after = await rig.cards();
      expect(cardStates(after), [
        'search_source:unknown',
        'search_source:skipped',
      ]);
      // Running -> unknown kept the real committed start record (state-only).
      expect(after[0].parts.whereType<SentPart>().single, realStart);
      // Unstarted sibling skipped by recovery gets SentPart(nothing).
      expect(
        after[1].parts.whereType<SentPart>().single.state,
        SentState.nothing,
      );
    });

    test('Fix 4: clearProviderBlobs then Retry keeps per-turn source cap and rate-limit history; new send resets', () async {
      final observedUsages = <TurnItemUsage>[];
      const fourRuns = ToolSent(
        state: SentState.finished,
        installId: 'src.yt',
        source: 'YouTube',
        hosts: ['music.youtube.com'],
        runs: [
          SentRun(script: 'music.search'),
          SentRun(script: 'music.search'),
          SentRun(script: 'detail'),
          SentRun(script: 'music.related'),
        ],
        rateLimited: true,
      );
      final src = FakeTool(
        'search_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          observedUsages.add(await env.turnUsage());
          if (args['tag'] == 'seed') {
            return const ToolOutcome.ok('{"items":[]}', sent: fourRuns);
          }
          return const ToolOutcome.ok(
            '{"items":[]}',
            sent: ToolSent.nothing(installId: 'src.yt'),
          );
        },
      );
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [src],
        script: [
          // Turn 1, Round 1: source tool executes 4 runs and hits rate limit.
          replies(
            '',
            calls: [
              toolCall('search_source', {'tag': 'seed'}),
            ],
          ),
          // Turn 1, Round 2: model round fails -> retryable turn.
          (ctl) async => const RunFailed(RunFailReason.internal),
          // Turn 1, Retry Round: checks turnUsage after clearProviderBlobs.
          replies(
            '',
            calls: [
              toolCall('search_source', {'tag': 'after_retry'}),
            ],
          ),
          replies('retry done'),
          // Turn 2 (new send): checks turnUsage reset.
          replies(
            '',
            calls: [
              toolCall('search_source', {'tag': 'new_turn'}),
            ],
          ),
          replies('turn 2 done'),
        ],
      );

      await rig.send('turn 1');
      expect(rig.driver.turnState, TurnState.error);

      // Provider removed / reinstalled: clears blobs and flattens turn 1.
      expect(await rig.store.clearProviderBlobs(installId: 'plug'), 1);
      // Discarded tool card is deleted under S11.
      expect(await rig.cards(), isEmpty);

      // Retry must still see the 4 runs and rateLimited flag from before cleanup.
      await ((await rig.driver.retry()) as DriverStarted).done;
      expect(observedUsages, hasLength(2));
      expect(observedUsages[1].sourceRuns, 4);
      expect(observedUsages[1].runsForSource('src.yt'), 4);
      expect(observedUsages[1].canRunSource('src.yt'), isFalse);
      expect(observedUsages[1].isSourceRateLimited('src.yt'), isTrue);
      // Aggregate metadata never leaks into the model request.
      expect(
        jsonEncode(rig.runner.requests[2].input),
        isNot(contains('source_usage')),
      );

      // A new user message resets the cap and rate-limit history.
      await rig.send('turn 2');
      expect(observedUsages, hasLength(3));
      expect(observedUsages[2].sourceRuns, 0);
      expect(observedUsages[2].runsForSource('src.yt'), 0);
      expect(observedUsages[2].canRunSource('src.yt'), isTrue);
      expect(observedUsages[2].isSourceRateLimited('src.yt'), isFalse);
    });

    test('Fix 4b: repeated clearProviderBlobs + Retry cycles accumulate without reset or double counting', () async {
      final observedUsages = <TurnItemUsage>[];
      const twoRuns = ToolSent(
        state: SentState.finished,
        installId: 'src.yt',
        source: 'YouTube',
        runs: [
          SentRun(script: 'music.search'),
          SentRun(script: 'detail'),
        ],
      );
      final src = FakeTool(
        'search_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          observedUsages.add(await env.turnUsage());
          if (args['tag'] == 'check') {
            return const ToolOutcome.ok(
              '{"items":[]}',
              sent: ToolSent.nothing(),
            );
          }
          return const ToolOutcome.ok('{"items":[]}', sent: twoRuns);
        },
      );
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [src],
        script: [
          replies(
            '',
            calls: [
              toolCall('search_source', {'tag': 'r1'}),
            ],
          ),
          (ctl) async => const RunFailed(RunFailReason.internal),
          replies(
            '',
            calls: [
              toolCall('search_source', {'tag': 'r2'}),
            ],
          ),
          (ctl) async => const RunFailed(RunFailReason.internal),
          replies(
            '',
            calls: [
              toolCall('search_source', {'tag': 'check'}),
            ],
          ),
          replies('done'),
        ],
      );

      await rig.send('turn 1');
      expect(await rig.store.clearProviderBlobs(installId: 'plug'), 1);

      await ((await rig.driver.retry()) as DriverStarted).done;
      expect(observedUsages[1].sourceRuns, 2);
      expect(await rig.store.clearProviderBlobs(installId: 'plug'), 1);

      await ((await rig.driver.retry()) as DriverStarted).done;
      expect(observedUsages[2].sourceRuns, 4);
      expect(observedUsages[2].runsForSource('src.yt'), 4);
      expect(observedUsages[2].canRunSource('src.yt'), isFalse);
    });
  });

  group('Round 2 fixes: record contract, snapshots, completed flatten, too-large start', () {
    late Rig rig;
    tearDown(() => rig.dispose());

    test('Fix R2-1a: start on A then final ToolSent.nothing(installId: B) keeps usage on A and A cap counts it', () async {
      TurnItemUsage? seenNext;
      bool? secondStartOnB;
      var runBCalls = 0;

      const fourRunsA = ToolSent(
        state: SentState.started,
        installId: 'src.A',
        source: 'Source A',
        runs: [
          SentRun(script: 'music.search'),
          SentRun(script: 'music.search'),
          SentRun(script: 'detail'),
          SentRun(script: 'music.related'),
        ],
        rateLimited: true,
      );
      const fiveRunsB = ToolSent(
        state: SentState.started,
        installId: 'src.B',
        source: 'Source B',
        runs: [
          SentRun(script: 'music.search'),
          SentRun(script: 'music.search'),
          SentRun(script: 'detail'),
          SentRun(script: 'music.related'),
          SentRun(script: 'music.home'),
        ],
      );

      final switcher = FakeTool(
        'install_switch_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          expect(await env.recordSent(fourRunsA), isTrue);
          secondStartOnB = await env.recordSent(fiveRunsB);
          if (secondStartOnB!) {
            runBCalls++;
          }
          return const ToolOutcome.error(
            'switched',
            sent: ToolSent.nothing(installId: 'src.B', source: 'Source B'),
          );
        },
      );
      final observer = FakeTool(
        'check_usage_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          seenNext = await env.turnUsage();
          return const ToolOutcome.ok('{"ok":true}', sent: ToolSent.nothing());
        },
      );
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [switcher, observer],
        script: [
          replies(
            '',
            calls: [
              toolCall('install_switch_source'),
              toolCall('check_usage_source'),
            ],
          ),
          replies('done'),
        ],
      );

      await rig.send('go');

      expect(secondStartOnB, isFalse);
      expect(runBCalls, 0);
      final cards = await rig.cards();
      final sent0 = cards[0].parts.whereType<SentPart>().single;
      expect(sent0.installId, 'src.A');
      expect(sent0.source, 'Source A');
      expect(sent0.runs, fourRunsA.runs);
      expect(sent0.rateLimited, isTrue);

      expect(seenNext, isNotNull);
      expect(seenNext!.sourceRuns, 4);
      expect(seenNext!.runsForSource('src.A'), 4);
      expect(seenNext!.canRunSource('src.A'), isFalse);
      expect(seenNext!.isSourceRateLimited('src.A'), isTrue);
      expect(seenNext!.runsForSource('src.B'), 0);
      expect(seenNext!.canRunSource('src.B'), isTrue);
      expect(seenNext!.isSourceRateLimited('src.B'), isFalse);
    });

    test('Fix R2-1b: non-prefix second starts [detail] and [detail, home] after [search] return false without dispatch; repeated identical run [search, search] is accepted', () async {
      bool? badSecondStart;
      bool? badGrowingPrefixStart;
      bool? repeatSecondStart;
      var badRunnerCalls = 0;
      var repeatRunnerCalls = 0;
      TurnItemUsage? seenUsage;

      final nonPrefix = FakeTool(
        'non_prefix_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          expect(
            await env.recordSent(
              const ToolSent(
                state: SentState.started,
                installId: 'src.A',
                runs: [SentRun(script: 'music.search')],
              ),
            ),
            isTrue,
          );
          badRunnerCalls++;
          badSecondStart = await env.recordSent(
            const ToolSent(
              state: SentState.started,
              installId: 'src.A',
              runs: [SentRun(script: 'detail')],
            ),
          );
          if (badSecondStart!) {
            badRunnerCalls++;
          }
          badGrowingPrefixStart = await env.recordSent(
            const ToolSent(
              state: SentState.started,
              installId: 'src.A',
              runs: [
                SentRun(script: 'detail'),
                SentRun(script: 'music.home'),
              ],
            ),
          );
          if (badGrowingPrefixStart!) {
            badRunnerCalls++;
          }
          return const ToolOutcome.error('bad second start');
        },
      );
      final repeated = FakeTool(
        'repeated_run_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          expect(
            await env.recordSent(
              const ToolSent(
                state: SentState.started,
                installId: 'src.B',
                runs: [SentRun(script: 'music.search')],
              ),
            ),
            isTrue,
          );
          repeatRunnerCalls++;
          repeatSecondStart = await env.recordSent(
            const ToolSent(
              state: SentState.started,
              installId: 'src.B',
              runs: [
                SentRun(script: 'music.search'),
                SentRun(script: 'music.search'),
              ],
            ),
          );
          if (repeatSecondStart!) {
            repeatRunnerCalls++;
          }
          return const ToolOutcome.ok(
            '{"items":[]}',
            sent: ToolSent(
              state: SentState.finished,
              installId: 'src.B',
              runs: [
                SentRun(script: 'music.search'),
                SentRun(script: 'music.search'),
              ],
            ),
          );
        },
      );
      final observer = FakeTool(
        'check_usage_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          seenUsage = await env.turnUsage();
          return const ToolOutcome.ok('{"ok":true}', sent: ToolSent.nothing());
        },
      );
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [nonPrefix, repeated, observer],
        script: [
          replies(
            '',
            calls: [
              toolCall('non_prefix_source'),
              toolCall('repeated_run_source'),
              toolCall('check_usage_source'),
            ],
          ),
          replies('done'),
        ],
      );

      await rig.send('go');

      expect(badSecondStart, isFalse);
      expect(badGrowingPrefixStart, isFalse);
      expect(badRunnerCalls, 1);
      expect(repeatSecondStart, isTrue);
      expect(repeatRunnerCalls, 2);

      final cards = await rig.cards();
      final sent0 = cards[0].parts.whereType<SentPart>().single;
      expect(sent0.installId, 'src.A');
      expect(sent0.runs, const [SentRun(script: 'music.search')]);

      final sent1 = cards[1].parts.whereType<SentPart>().single;
      expect(sent1.installId, 'src.B');
      expect(sent1.runs, const [
        SentRun(script: 'music.search'),
        SentRun(script: 'music.search'),
      ]);

      expect(seenUsage, isNotNull);
      expect(seenUsage!.sourceRuns, 3);
      expect(seenUsage!.runsForSource('src.A'), 1);
      expect(seenUsage!.runsForSource('src.B'), 2);
    });

    test('Fix R2-1c: same-length conflicting final keeps committed runs and rate-limit flag', () async {
      TurnItemUsage? seenUsage;
      const committedRuns = [
        SentRun(
          script: 'music.search',
          fields: [SentField(label: 'query', value: 'real query')],
        ),
        SentRun(script: 'detail'),
      ];
      const conflictingFinal = ToolSent(
        state: SentState.finished,
        installId: 'src.A',
        runs: [
          SentRun(
            script: 'music.search',
            fields: [SentField(label: 'query', value: 'forged query')],
          ),
          SentRun(script: 'music.home'),
        ],
      );
      final tool = FakeTool(
        'conflicting_final_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          expect(
            await env.recordSent(
              const ToolSent(
                state: SentState.started,
                installId: 'src.A',
                source: 'Source A',
                runs: committedRuns,
                rateLimited: true,
              ),
            ),
            isTrue,
          );
          return const ToolOutcome.ok('{"items":[]}', sent: conflictingFinal);
        },
      );
      final observer = FakeTool(
        'check_usage_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          seenUsage = await env.turnUsage();
          return const ToolOutcome.ok('{"ok":true}', sent: ToolSent.nothing());
        },
      );
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [tool, observer],
        script: [
          replies(
            '',
            calls: [
              toolCall('conflicting_final_source'),
              toolCall('check_usage_source'),
            ],
          ),
          replies('done'),
        ],
      );

      await rig.send('go');

      final cards = await rig.cards();
      final sent0 = cards[0].parts.whereType<SentPart>().single;
      expect(sent0.installId, 'src.A');
      expect(sent0.runs, committedRuns);
      expect(sent0.rateLimited, isTrue);

      expect(seenUsage, isNotNull);
      expect(seenUsage!.sourceRuns, 2);
      expect(seenUsage!.runsForSource('src.A'), 2);
      expect(seenUsage!.isSourceRateLimited('src.A'), isTrue);
    });

    test('Fix R2-2: recordSent deep-copies mutable lists/maps before await so later mutation + timeout or throw stores only run 1', () async {
      // 1) Reused growable runs/hosts/handles mutated before 2nd write times out.
      final secondWriteEntered = Completer<void>();
      final releaseSecondWrite = Completer<void>();
      final detachedDone = Completer<void>();
      var putCount = 0;

      final timeoutMutator = FakeTool(
        'mutable_timeout_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          try {
            final runs = <SentRun>[
              const SentRun(
                script: 'music.search',
                fields: [SentField(label: 'query', value: 'first')],
              ),
            ];
            final hosts = <String>['a.example'];
            final handles = <String, SentHandle>{
              'h1': const SentHandle(kind: 'album', value: 'v1'),
            };
            final shared = ToolSent(
              state: SentState.started,
              installId: 'src.yt',
              source: 'YouTube',
              hosts: hosts,
              runs: runs,
              handles: handles,
            );

            expect(await env.recordSent(shared), isTrue);

            // Mutate the same collections in place before the 2nd write.
            runs.add(const SentRun(script: 'detail'));
            hosts.add('mutated.example');
            handles['h2'] = const SentHandle(kind: 'artist', value: 'v2');

            await env.recordSent(shared);
            return const ToolOutcome.error('cancelled');
          } finally {
            if (!detachedDone.isCompleted) detachedDone.complete();
          }
        },
      );

      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [timeoutMutator],
        script: [
          replies('', calls: [toolCall('mutable_timeout_source')]),
          replies('timed out'),
        ],
      );
      final hooked = _HookedLoopStore(rig.store);
      hooked.onPutRunningPart = (id, part) async {
        putCount++;
        if (putCount == 2) {
          secondWriteEntered.complete();
          await releaseSecondWrite.future;
          return false;
        }
        return rig.store.putRunningPart(id, part);
      };
      await rig.driver.dispose();
      rig.driver = rig.newDriver(
        store: hooked,
        toolTimeout: const Duration(milliseconds: 25),
      );

      final sending = rig.send('go');
      await sending;
      if (!releaseSecondWrite.isCompleted) releaseSecondWrite.complete();
      await detachedDone.future;

      final card0 = (await rig.cards()).single;
      expect(card0.state, AiMessageState.error);
      final sent0 = card0.parts.whereType<SentPart>().single;
      expect(sent0.runs, const [
        SentRun(
          script: 'music.search',
          fields: [SentField(label: 'query', value: 'first')],
        ),
      ]);
      expect(sent0.hosts, const ['a.example']);
      expect(sent0.handles, const {
        'h1': SentHandle(kind: 'album', value: 'v1'),
      });
      expect(secondWriteEntered.isCompleted, isTrue);
      await rig.dispose();

      // 2) Reused growable runs + nested fields mutated before 2nd write throws.
      var putCount2 = 0;
      final throwMutator = FakeTool(
        'mutable_throw_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          final fields = <SentField>[
            const SentField(label: 'query', value: 'first'),
          ];
          final runs = <SentRun>[
            SentRun(script: 'music.search', fields: fields),
          ];
          final shared = ToolSent(
            state: SentState.started,
            installId: 'src.yt',
            source: 'YouTube',
            runs: runs,
          );
          expect(await env.recordSent(shared), isTrue);
          // Append run 2 to the same list, then mutate nested fields after
          // calling recordSent (before the async write completes).
          runs.add(const SentRun(script: 'detail'));
          final secondWrite = env.recordSent(shared);
          fields.add(const SentField(label: 'extra', value: 'mutated'));
          await secondWrite;
          return const ToolOutcome.error('unreachable');
        },
      );
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [throwMutator],
        script: [
          replies('', calls: [toolCall('mutable_throw_source')]),
          replies('recovered'),
        ],
      );
      final hooked2 = _HookedLoopStore(rig.store);
      hooked2.onPutRunningPart = (id, part) async {
        putCount2++;
        if (putCount2 == 2) throw StateError('sqlite busy');
        return rig.store.putRunningPart(id, part);
      };
      await rig.driver.dispose();
      rig.driver = rig.newDriver(store: hooked2);

      await rig.send('go');

      expect(putCount2, 2);
      final card1 = (await rig.cards()).single;
      expect(card1.state, AiMessageState.error);
      final sent1 = card1.parts.whereType<SentPart>().single;
      expect(sent1.runs, const [
        SentRun(
          script: 'music.search',
          fields: [SentField(label: 'query', value: 'first')],
        ),
      ]);
      expect(TurnItemUsage.fromParts(card1.parts).sourceRuns, 1);
    });

    test('Fix R2-3: flattening a completed turn folds SourceUsagePart on its user row, never leaks on wire, and a new send reads 0 usage', () async {
      final observedUsages = <TurnItemUsage>[];
      const threeRuns = ToolSent(
        state: SentState.finished,
        installId: 'src.yt',
        source: 'YouTube',
        runs: [
          SentRun(script: 'music.search'),
          SentRun(script: 'detail'),
          SentRun(script: 'music.related'),
        ],
        rateLimited: true,
      );
      final src = FakeTool(
        'search_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          observedUsages.add(await env.turnUsage());
          if (args['tag'] == 'turn1') {
            return const ToolOutcome.ok('{"items":[]}', sent: threeRuns);
          }
          return const ToolOutcome.ok(
            '{"items":[]}',
            sent: ToolSent.nothing(installId: 'src.yt'),
          );
        },
      );
      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [src],
        script: [
          // Turn 1 completes cleanly (non-retryable).
          replies(
            '',
            calls: [
              toolCall('search_source', {'tag': 'turn1'}),
            ],
          ),
          replies('turn 1 complete'),
          // Turn 2 (new send) checks turnUsage.
          replies(
            '',
            calls: [
              toolCall('search_source', {'tag': 'turn2'}),
            ],
          ),
          replies('turn 2 complete'),
        ],
      );

      await rig.send('turn 1');
      expect(rig.driver.turnState, TurnState.idle);

      // Flatten the completed (non-retryable) turn.
      final user1 = (await rig.rows()).firstWhere(
        (m) => m.role == AiMessageRole.user,
      );
      expect(await rig.store.flattenTurn(user1.id), isTrue);
      // Repeated flatten must not double count.
      expect(await rig.store.flattenTurn(user1.id), isTrue);

      final flattenedUser1 = (await rig.store.message(user1.id))!.message;
      expect(
        flattenedUser1.parts.whereType<SourceUsagePart>().single,
        const SourceUsagePart(
          sourceRuns: 3,
          runsByInstall: {'src.yt': 3},
          rateLimitedInstalls: {'src.yt'},
        ),
      );
      expect(await rig.cards(), isEmpty);

      // New send starts a new turn: reads 0 usage and never sends SourceUsagePart.
      await rig.send('turn 2');
      expect(observedUsages, hasLength(2));
      expect(observedUsages[1].sourceRuns, 0);
      expect(observedUsages[1].runsForSource('src.yt'), 0);
      expect(observedUsages[1].canRunSource('src.yt'), isTrue);
      expect(observedUsages[1].isSourceRateLimited('src.yt'), isFalse);
      expect(
        jsonEncode(rig.runner.requests[2].input),
        isNot(contains('source_usage')),
      );
    });

    test('Fix R2-5: start write failing with LoopStoreTooLarge returns false, skips dispatch, and cannot be charged by a compact final after first or second refusal', () async {
      bool? recordResultNoSent;
      bool? recordResultFirstCompact;
      bool? firstStartOk;
      bool? recordResultSecondCompact;
      var runnerCalls0 = 0;
      var runnerCalls1 = 0;
      var runnerCalls2 = 0;
      TurnItemUsage? seenUsage;

      final hugeFirst = ToolSent(
        state: SentState.started,
        installId: 'src.yt',
        source: 'YouTube',
        runs: [
          SentRun(
            script: 'music.search',
            fields: [SentField(label: 'query', value: 'x' * 700)],
          ),
        ],
      );
      const smallFirst = ToolSent(
        state: SentState.started,
        installId: 'src.yt',
        source: 'YouTube',
        runs: [SentRun(script: 'music.search')],
      );
      final hugeSecond = ToolSent(
        state: SentState.started,
        installId: 'src.yt',
        source: 'YouTube',
        runs: [
          const SentRun(script: 'music.search'),
          SentRun(
            script: 'detail',
            fields: [SentField(label: 'query', value: 'x' * 700)],
          ),
        ],
      );
      const compactFirstFinal = ToolSent(
        state: SentState.finished,
        installId: 'src.yt',
        source: 'YouTube',
        hosts: ['music.youtube.com'],
        runs: [SentRun(script: 'music.search')],
        rateLimited: true,
      );
      const compactSecondFinal = ToolSent(
        state: SentState.finished,
        installId: 'src.yt',
        source: 'YouTube',
        hosts: ['music.youtube.com'],
        runs: [
          SentRun(script: 'music.search'),
          SentRun(script: 'detail'),
        ],
        handles: {'a1.0': SentHandle(kind: 'album', value: 'alb_1')},
        rateLimited: true,
      );

      final srcNoSent = FakeTool(
        'oversized_0',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          final ok = await env.recordSent(hugeFirst);
          recordResultNoSent = ok;
          if (!ok) {
            return const ToolOutcome.error('start record too large');
          }
          runnerCalls0++;
          return const ToolOutcome.ok('{"items":[]}', sent: _finalSent);
        },
      );
      final srcFirstCompact = FakeTool(
        'oversized_1',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          final ok = await env.recordSent(hugeFirst);
          recordResultFirstCompact = ok;
          if (!ok) {
            return const ToolOutcome.error(
              'first start too large',
              sent: compactFirstFinal,
            );
          }
          runnerCalls1++;
          return const ToolOutcome.ok('{"items":[]}', sent: compactFirstFinal);
        },
      );
      final srcSecondCompact = FakeTool(
        'oversized_2',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          firstStartOk = await env.recordSent(smallFirst);
          if (!firstStartOk!) {
            return const ToolOutcome.error('unexpected first refusal');
          }
          runnerCalls2++;
          final ok2 = await env.recordSent(hugeSecond);
          recordResultSecondCompact = ok2;
          if (!ok2) {
            return const ToolOutcome.error(
              'second start too large',
              sent: compactSecondFinal,
            );
          }
          runnerCalls2++;
          return const ToolOutcome.ok('{"items":[]}', sent: compactSecondFinal);
        },
      );
      final observer = FakeTool(
        'check_usage',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          seenUsage = await env.turnUsage();
          return const ToolOutcome.ok('{"ok":true}', sent: ToolSent.nothing());
        },
      );

      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [srcNoSent, srcFirstCompact, srcSecondCompact, observer],
        limits: const ConversationStoreLimits(partsJsonBytes: 640),
        script: [
          replies(
            '',
            calls: [
              toolCall('oversized_0'),
              toolCall('oversized_1'),
              toolCall('oversized_2'),
              toolCall('check_usage'),
            ],
          ),
          replies('done'),
        ],
      );

      await rig.send('go');

      expect(recordResultNoSent, isFalse);
      expect(recordResultFirstCompact, isFalse);
      expect(firstStartOk, isTrue);
      expect(recordResultSecondCompact, isFalse);
      expect(runnerCalls0, 0);
      expect(runnerCalls1, 0);
      expect(runnerCalls2, 1);
      expect(rig.errors, isEmpty);

      final cards = await rig.cards();
      expect(cards, hasLength(4));

      // Call 0: refused first start with no final sent -> explicit nothing.
      expect(cards[0].state, AiMessageState.error);
      expect(resultText(cards[0]), 'start record too large');
      final sent0 = cards[0].parts.whereType<SentPart>().single;
      expect(sent0.state, SentState.nothing);
      expect(sent0.runs, isEmpty);
      expect(TurnItemUsage.fromParts(cards[0].parts).sourceRuns, 0);

      // Call 1: refused first start + compact final listing the refused run -> 0 stored runs.
      expect(cards[1].state, AiMessageState.error);
      expect(resultText(cards[1]), 'first start too large');
      final sent1 = cards[1].parts.whereType<SentPart>().single;
      expect(sent1.state, SentState.nothing);
      expect(sent1.runs, isEmpty);
      expect(sent1.rateLimited, isFalse);
      expect(TurnItemUsage.fromParts(cards[1].parts).sourceRuns, 0);

      // Call 2: accepted first start + refused second start + compact final listing both -> 1 stored run, completion metadata + rateLimited kept.
      expect(cards[2].state, AiMessageState.error);
      expect(resultText(cards[2]), 'second start too large');
      final sent2 = cards[2].parts.whereType<SentPart>().single;
      expect(sent2.state, SentState.finished);
      expect(sent2.installId, 'src.yt');
      expect(sent2.runs, const [SentRun(script: 'music.search')]);
      expect(sent2.hosts, const ['music.youtube.com']);
      expect(sent2.handles, const {
        'a1.0': SentHandle(kind: 'album', value: 'alb_1'),
      });
      expect(sent2.rateLimited, isTrue);
      expect(TurnItemUsage.fromParts(cards[2].parts).sourceRuns, 1);

      expect(seenUsage, isNotNull);
      expect(seenUsage!.sourceRuns, 1);
      expect(seenUsage!.runsForSource('src.yt'), 1);
      expect(seenUsage!.isSourceRateLimited('src.yt'), isTrue);
    });
  });

  group('Round 3 fixes: start validation and refused-start finalization', () {
    late Rig rig;
    tearDown(() => rig.dispose());

    test('Fix R3-1: start gate requires non-empty installId and runs on first start and exact installId on later starts', () async {
      bool? secondNullStart;
      bool? firstNullStart;
      bool? firstEmptyIdStart;
      bool? firstEmptyRunsStart;
      var runnerCallsA = 0;
      var runnerCallsNull = 0;
      var runnerCallsEmpty = 0;
      TurnItemUsage? seenUsage;

      final nullSecond = FakeTool(
        'null_second_start',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          expect(
            await env.recordSent(
              const ToolSent(
                state: SentState.started,
                installId: 'src.A',
                source: 'Source A',
                runs: [SentRun(script: 'music.search')],
              ),
            ),
            isTrue,
          );
          runnerCallsA++;
          secondNullStart = await env.recordSent(
            const ToolSent(
              state: SentState.started,
              runs: [
                SentRun(script: 'music.search'),
                SentRun(script: 'detail'),
              ],
            ),
          );
          if (secondNullStart!) {
            runnerCallsA++;
          }
          return const ToolOutcome.error('missing install id on second start');
        },
      );
      final nullFirst = FakeTool(
        'null_first_start',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          firstNullStart = await env.recordSent(
            const ToolSent(
              state: SentState.started,
              runs: [SentRun(script: 'music.search')],
            ),
          );
          if (firstNullStart!) {
            runnerCallsNull++;
          }
          firstEmptyIdStart = await env.recordSent(
            const ToolSent(
              state: SentState.started,
              installId: '',
              runs: [SentRun(script: 'music.search')],
            ),
          );
          if (firstEmptyIdStart!) {
            runnerCallsNull++;
          }
          return const ToolOutcome.error('missing install id on first start');
        },
      );
      final emptyRunsFirst = FakeTool(
        'empty_runs_first_start',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          firstEmptyRunsStart = await env.recordSent(
            const ToolSent(
              state: SentState.started,
              installId: 'src.A',
              source: 'Source A',
            ),
          );
          if (firstEmptyRunsStart!) {
            runnerCallsEmpty++;
          }
          return const ToolOutcome.error('empty runs on first start');
        },
      );
      final observer = FakeTool(
        'check_usage_source',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          seenUsage = await env.turnUsage();
          return const ToolOutcome.ok('{"ok":true}', sent: ToolSent.nothing());
        },
      );

      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [nullSecond, nullFirst, emptyRunsFirst, observer],
        script: [
          replies(
            '',
            calls: [
              toolCall('null_second_start'),
              toolCall('null_first_start'),
              toolCall('empty_runs_first_start'),
              toolCall('check_usage_source'),
            ],
          ),
          replies('done'),
        ],
      );

      await rig.send('go');

      expect(secondNullStart, isFalse);
      expect(runnerCallsA, 1);
      expect(firstNullStart, isFalse);
      expect(firstEmptyIdStart, isFalse);
      expect(runnerCallsNull, 0);
      expect(firstEmptyRunsStart, isFalse);
      expect(runnerCallsEmpty, 0);

      final cards = await rig.cards();
      final sent0 = cards[0].parts.whereType<SentPart>().single;
      expect(sent0.installId, 'src.A');
      expect(sent0.runs, const [SentRun(script: 'music.search')]);

      final sent1 = cards[1].parts.whereType<SentPart>().single;
      expect(sent1.state, SentState.nothing);
      expect(sent1.runs, isEmpty);

      final sent2 = cards[2].parts.whereType<SentPart>().single;
      expect(sent2.state, SentState.nothing);
      expect(sent2.runs, isEmpty);

      expect(seenUsage, isNotNull);
      expect(seenUsage!.sourceRuns, 1);
      expect(seenUsage!.runsForSource('src.A'), 1);
      expect(seenUsage!.sourceRunsByInstall, const {'src.A': 1});
    });

    test('Fix R3-2: refused start restriction clears once a later valid start commits', () async {
      var calls0 = 0;
      var calls1 = 0;

      final recoverFirst = FakeTool(
        'recover_first',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          expect(
            await env.recordSent(
              const ToolSent(
                state: SentState.started,
                runs: [SentRun(script: 'music.search')],
              ),
            ),
            isFalse,
          );
          expect(
            await env.recordSent(
              const ToolSent(
                state: SentState.started,
                installId: 'src.A',
                runs: [SentRun(script: 'music.search')],
              ),
            ),
            isTrue,
          );
          calls0++;
          return const ToolOutcome.ok(
            '{"items":[]}',
            sent: ToolSent(
              state: SentState.finished,
              installId: 'src.A',
              runs: [SentRun(script: 'music.search')],
            ),
          );
        },
      );
      final recoverSecond = FakeTool(
        'recover_second',
        group: AiToolGroup.onlineSources,
        onRun: (args, env) async {
          expect(
            await env.recordSent(
              const ToolSent(
                state: SentState.started,
                installId: 'src.B',
                runs: [SentRun(script: 'music.search')],
              ),
            ),
            isTrue,
          );
          calls1++;
          expect(
            await env.recordSent(
              const ToolSent(
                state: SentState.started,
                runs: [
                  SentRun(script: 'music.search'),
                  SentRun(script: 'detail'),
                ],
              ),
            ),
            isFalse,
          );
          expect(
            await env.recordSent(
              const ToolSent(
                state: SentState.started,
                installId: 'src.B',
                runs: [
                  SentRun(script: 'music.search'),
                  SentRun(script: 'detail'),
                ],
              ),
            ),
            isTrue,
          );
          calls1++;
          return const ToolOutcome.ok(
            '{"items":[]}',
            sent: ToolSent(
              state: SentState.finished,
              installId: 'src.B',
              runs: [
                SentRun(script: 'music.search'),
                SentRun(script: 'detail'),
              ],
            ),
          );
        },
      );

      rig = await Rig.create(
        permission: AiPermission.readOnly,
        tools: [recoverFirst, recoverSecond],
        script: [
          replies(
            '',
            calls: [toolCall('recover_first'), toolCall('recover_second')],
          ),
          replies('done'),
        ],
      );

      await rig.send('go');

      expect(calls0, 1);
      expect(calls1, 2);
      final cards = await rig.cards();
      final sent0 = cards[0].parts.whereType<SentPart>().single;
      expect(sent0.state, SentState.finished);
      expect(sent0.installId, 'src.A');
      expect(sent0.runs, const [SentRun(script: 'music.search')]);

      final sent1 = cards[1].parts.whereType<SentPart>().single;
      expect(sent1.state, SentState.finished);
      expect(sent1.installId, 'src.B');
      expect(sent1.runs, const [
        SentRun(script: 'music.search'),
        SentRun(script: 'detail'),
      ]);
    });
  });
}
