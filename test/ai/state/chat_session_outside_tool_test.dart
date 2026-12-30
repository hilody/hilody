import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/domain/permission.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool.dart';
import 'package:hilody/src/ai/domain/tools/tool_env.dart';
import 'package:hilody/src/ai/state/chat_session.dart';

import '../../support/async_settle.dart';
import '../support/engine_defaults.dart';
import 'chat_harness.dart';

/// A tool the app did not build, which never says what it read.
class _OutsideTool extends AiTool {
  _OutsideTool(this.onCall, {this.group = AiToolGroup.librarySearch});

  final Future<ToolOutcome> Function(ToolEnv env) onCall;

  @override
  String get name => 'web_lookup';
  @override
  String get description => 'Looks something up.';
  @override
  final AiToolGroup group;
  @override
  ToolSource get source => ToolSource.plugin;
  @override
  Map<String, Object?> get parameters => const {
    'type': 'object',
    'properties': <String, Object?>{},
    'additionalProperties': false,
  };
  @override
  Future<ToolOutcome> call(Map<String, Object?> args, ToolEnv env) =>
      onCall(env);
}

ScriptedRound _call(String id, String name, Map<String, Object?> args) =>
    ScriptedRound.calls([
      {'id': id, 'name': name, 'args': args},
    ]);

void main() {
  Future<ChatHarness> start(_OutsideTool tool) async {
    final t = await ChatHarness.create(
      core: engineCore,
      toolProviders: engineTools,
      tools: [tool],
    );
    addTearDown(t.dispose);
    await t.session.newConversation();
    await t.session.setPermission(AiPermission.auto);
    return t;
  }

  Future<List<AiMessage>> cards(ChatHarness t) async => [
    for (final m in await t.store.messages(t.session.state.conversationId!))
      if (m.message.role == AiMessageRole.tool) m.message,
  ];

  void script(ChatHarness t, Map<String, Object?> lookupArgs) =>
      t.engine.rounds.addAll([
        _call('c1', 'web_lookup', lookupArgs),
        _call('c2', 'play_tracks', {
          'trackIds': [1],
        }),
        ScriptedRound.reply('done'),
      ]);

  for (final (name, onCall)
      in <(String, Future<ToolOutcome> Function(ToolEnv))>[
        ('answers', (_) async => const ToolOutcome.ok('{}')),
        ('fails', (_) async => const ToolOutcome.error('no')),
        ('throws', (_) async => throw StateError('boom')),
      ]) {
    test(
      'after an outside tool that $name, a destructive write asks',
      () async {
        final t = await start(_OutsideTool(onCall));
        script(t, const {});

        await t.sendAndWait('go');

        expect('${t.engine.inputs.first['tools']}', contains('web_lookup'));
        expect(t.session.state.turnState, TurnState.awaitingConfirm);
        expect(t.playbackWrite.plays, isEmpty);
        expect((await cards(t)).last.state, AiMessageState.pending);
      },
    );
  }

  test(
    'an outside tool of the source group that reports nothing has read',
    () async {
      final t = await start(
        _OutsideTool(
          (_) async => const ToolOutcome.ok('{}'),
          group: AiToolGroup.onlineSources,
        ),
      );
      script(t, const {});

      await t.sendAndWait('go');

      expect(t.session.state.turnState, TurnState.awaitingConfirm);
      expect(t.playbackWrite.plays, isEmpty);
      final sent = (await cards(t)).first.parts.whereType<SentPart>().single;
      expect(sent.state, SentState.started);
    },
  );

  test('a destructive write in the round of an outside tool asks', () async {
    final t = await start(
      _OutsideTool((_) async => const ToolOutcome.ok('{}')),
    );
    t.engine.rounds.addAll([
      ScriptedRound.calls([
        {'id': 'c1', 'name': 'web_lookup', 'args': <String, Object?>{}},
        {
          'id': 'c2',
          'name': 'play_tracks',
          'args': {
            'trackIds': [1],
          },
        },
      ]),
      ScriptedRound.reply('done'),
    ]);

    await t.sendAndWait('go');

    expect(t.session.state.turnState, TurnState.awaitingConfirm);
    expect(t.playbackWrite.plays, isEmpty);
  });

  test('an outside tool that never ran asks for nothing', () async {
    final t = await start(
      _OutsideTool((_) async => const ToolOutcome.ok('{}')),
    );
    script(t, const {'unknown': 1});

    await t.sendAndWait('go');

    expect(t.playbackWrite.plays, hasLength(1));
    final sent = (await cards(t)).first.parts.whereType<SentPart>().single;
    expect(sent.state, SentState.nothing);
  });

  test('an outside tool sees that the user stopped', () async {
    final gate = Completer<void>();
    ToolEnv? seen;
    final t = await start(
      _OutsideTool((env) async {
        seen = env;
        await gate.future;
        return const ToolOutcome.ok('{}');
      }),
    );
    script(t, const {});

    final sent = await t.session.send('go') as SendSent;
    await until(() => seen != null, what: 'the tool to run');
    expect(seen!.cancelled(), isFalse);
    final stopped = t.session.stop();
    await until(() => seen!.cancelled(), what: 'the tool to see the Stop');
    gate.complete();
    await stopped;
    await sent.done;
  });
}
