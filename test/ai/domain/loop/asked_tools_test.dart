import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/loop_store_adapter.dart';
import 'package:hilody/src/ai/domain/chat_core.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/hilody_chat_core.dart';
import 'package:hilody/src/ai/domain/input/chat_input_builder.dart';
import 'package:hilody/src/ai/domain/input/tool_selection.dart';
import 'package:hilody/src/ai/domain/loop/card_results.dart';
import 'package:hilody/src/ai/domain/loop/loop_driver.dart';
import 'package:hilody/src/ai/domain/loop/may_execute.dart';
import 'package:hilody/src/ai/domain/permission.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/domain/tools/ai_tool_registry.dart';
import 'package:hilody/src/ai/domain/variables/chip_scope.dart';

import 'loop_fixtures.dart';

class _NoScopes implements ChipScopePort {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

FakeTool _asked() => FakeTool('ask_a', onlyWhenAsked: true);

const _askedPart = AskedToolsPart(['ask_a']);

List<String> _offered(
  FakeTool tool, {
  Set<String> asked = const {},
  Set<String>? allowed,
  bool groupOn = true,
}) => [
  for (final t in offeredTools(
    AiToolRegistry([
      BuiltinToolProvider([tool]),
    ]),
    permission: AiPermission.auto,
    groupEnabled: (_) => groupOn,
    modelSupportsTools: true,
    allowed: allowed,
    asked: asked,
  ))
    t.name,
];

Future<void> _send(Rig rig, List<AiPart> parts) async {
  final r = await rig.driver.send(parts);
  if (r is DriverStarted) await r.done;
}

void main() {
  test('a tool that waits to be asked is offered only when asked, past the '
      'skill list but not past the group switch', () {
    final tool = _asked();
    expect(_offered(tool), isEmpty);
    expect(_offered(tool, asked: {'ask_a'}), ['ask_a']);
    expect(_offered(tool, asked: {'ask_a'}, allowed: {}), ['ask_a']);
    expect(_offered(tool, allowed: {'ask_a'}), isEmpty);
    expect(_offered(tool, asked: {'ask_a'}, groupOn: false), isEmpty);
  });

  test('the gate refuses a call the message did not ask for', () {
    ExecDecision gate(Set<String> asked) => mayExecute(
      call: ToolCallPart.parsed(id: 't1-r1-0', name: 'ask_a', args: const {}),
      tool: _asked(),
      permission: AiPermission.auto,
      groupEnabled: (AiToolGroup _) => true,
      round: const RoundBinding(
        installId: 'plug',
        installGeneration: 1,
        model: 'm1',
      ),
      current: const RoundBinding(
        installId: 'plug',
        installGeneration: 1,
        model: 'm1',
      ),
      asked: asked,
    );
    expect(
      gate(const {}),
      isA<ExecRefused>().having((d) => d.reason, 'r', ExecRefusal.notAsked),
    );
    expect(gate(const {'ask_a'}), isA<ExecAllowed>());
  });

  group('in the loop', () {
    late Rig rig;
    tearDown(() => rig.dispose());

    test('a message that does not ask neither sends nor runs it', () async {
      rig = await Rig.create(
        tools: [_asked()],
        script: [
          replies('', calls: [toolCall('ask_a')]),
          replies('done'),
        ],
      );

      await rig.send('go');

      expect(rig.runner.requests.first.input['tools'], isEmpty);
      expect(cardStates(await rig.cards()), ['ask_a:skipped']);
      expect(rig.tool('ask_a').runs, isEmpty);
    });

    test('an allowed row of a turn that did not ask is not run', () async {
      rig = await Rig.create(tools: [_asked()], script: [replies('after')]);
      await rig.seedRound(['ask_a']);

      await ((await rig.driver.retry()) as DriverStarted).done;

      final card = (await rig.cards()).single;
      expect(card.state, AiMessageState.skipped);
      expect(resultText(card), notAllowedNowText(ExecRefusal.notAsked));
      expect(rig.tool('ask_a').runs, isEmpty);
    });

    test(
      'a message that asks offers and runs it, and so does a retry',
      () async {
        rig = await Rig.create(
          tools: [_asked()],
          script: [
            (ctl) async => throw StateError('down'),
            replies('', calls: [toolCall('ask_a')]),
            replies('done'),
          ],
        );

        await _send(rig, const [TextPart('go'), _askedPart]);
        final again = await rig.driver.retry();
        if (again is DriverStarted) await again.done;

        for (final r in rig.runner.requests.take(2)) {
          expect('${r.input['tools']}', contains('ask_a'));
        }
        expect(rig.tool('ask_a').runs, hasLength(1));
      },
    );
  });

  test(
    'the skill size check builds the tools and prompt the round sends',
    () async {
      final rig = await Rig.create(
        tools: [
          FakeTool('web_search', onlyWhenAsked: true),
          FakeTool('read_a'),
        ],
        script: [replies('done')],
      );
      addTearDown(rig.dispose);
      final built = <ChatInputResult>[];
      debugOnSkillSizeCheck = built.add;
      addTearDown(() => debugOnSkillSizeCheck = null);

      final message = await const HilodyChatCore().prepare(
        PrepareRequest(
          text: 'go',
          chips: const [],
          skill: const AiSkill(
            id: 's',
            name: 'S',
            instructions: 'Do it.',
            tools: ['read_a'],
          ),
          conversation: rig.conv,
          store: LoopStoreAdapter(rig.store),
          env: rig.env,
          scopes: _NoScopes(),
          maxPartsBytes: 100000,
          varBypass: false,
          shortVersion: false,
          askedTools: const {'web_search'},
        ),
      );
      await _send(rig, message.parts);

      final checked = (built.single as ChatInputBuilt).input;
      final sent = rig.runner.requests.single.input;
      expect('${checked['tools']}', contains('web_search'));
      expect(checked['tools'], sent['tools']);
      String prompt(Map<String, Object?> input) =>
          (input['system']! as String).replaceAll('${input['boundary']}', '');
      expect(prompt(checked), contains('call `web_search`'));
      expect(prompt(checked), prompt(sent));
    },
  );

  test('prepare records only the asked tools that wait to be asked', () async {
    final rig = await Rig.create(tools: [_asked(), FakeTool('read_a')]);
    addTearDown(rig.dispose);
    Future<List<AiPart>> prepared(Set<String> names) async =>
        (await const HilodyChatCore().prepare(
          PrepareRequest(
            text: 'go',
            chips: const [],
            skill: null,
            conversation: rig.conv,
            store: LoopStoreAdapter(rig.store),
            env: rig.env,
            scopes: _NoScopes(),
            maxPartsBytes: 100000,
            varBypass: false,
            shortVersion: false,
            askedTools: names,
          ),
        )).parts;

    expect(await prepared({'ask_a', 'read_a', 'nothing'}), const [
      TextPart('go'),
      _askedPart,
    ]);
    expect(await prepared({'read_a'}), const [TextPart('go')]);
  });
}
