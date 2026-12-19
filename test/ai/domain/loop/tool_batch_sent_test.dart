import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/conversation_store.dart';
import 'package:hilody/src/ai/data/loop_store_adapter.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/loop_driver.dart';
import 'package:hilody/src/ai/domain/loop/loop_ports.dart';
import 'package:hilody/src/ai/domain/permission.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool.dart';
import 'package:hilody/src/ai/domain/tools/tool_env.dart';

import 'loop_fixtures.dart';

const _startSent = ToolSent(
  state: SentState.started,
  installId: 'src.yt',
  source: 'YouTube',
  runs: [
    SentRun(
      script: 'search',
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
      script: 'search',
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
              runs: [SentRun(script: 'search')],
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
}
