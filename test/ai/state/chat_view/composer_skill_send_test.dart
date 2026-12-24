import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/conversation_store.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/input/chat_input_builder.dart';
import 'package:hilody/src/ai/state/ai_settings_providers.dart';
import 'package:hilody/src/ai/state/chat_send.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/ai/state/chat_view/composer_skill.dart';
import 'package:hilody/src/ai/state/skill_ops.dart';

import '../chat_harness.dart';

void main() {
  late ChatHarness t;

  /// The chat's model with a window of [context] tokens: 1.5 bytes each.
  Future<void> open(int context, {int? partsBytes}) async {
    t = await ChatHarness.create(
      manifest: (m) {
        final chat = m['chat']! as Map<String, Object?>;
        final models = chat['models']! as List<Object?>;
        (models.single! as Map<String, Object?>)['context'] = context;
      },
      makeStore: partsBytes == null
          ? null
          : (db) => ConversationStore(
              db,
              limits: ConversationStoreLimits(partsJsonBytes: partsBytes),
            ),
    );
    await t.session.newConversation();
  }

  tearDown(() => t.dispose());

  int id() => t.session.state.conversationId!;

  Future<void> pick(String instructions) async {
    final written = await t.container.read(skillOpsProvider).create((
      name: 'DJ',
      description: 'd',
      instructions: instructions,
      tools: null,
    ));
    t.container
        .read(composerSkillOverridesProvider.notifier)
        .choose(id(), SkillChoice.skill((written as SkillWritten).id));
  }

  Future<List<AiMessage>> stored() async => [
    for (final m in await t.store.messages(id(), limit: 10)) m.message,
  ];

  test('a skill over the model window is refused before anything is '
      'stored', () async {
    await open(11000);
    // 16 000 bytes of instructions in a 16 500 byte window.
    await pick('é' * 8000);
    final result = await t.session.send('hi');
    expect(result, isA<SendSkillTooLarge>());
    final skill = (result as SendSkillTooLarge).skill;
    expect((skill.conversationId, skill.name), (id(), 'DJ'));
    expect(await stored(), isEmpty);
  });

  test('a skill that fits is sent', () async {
    await open(100000);
    await pick('é' * 8000);
    expect(await t.session.send('hi'), isA<SendSent>());
  });

  test('a message too large without the skill is not blamed on it', () async {
    await open(11000);
    await pick('Be a DJ.');
    final result = await t.session.send('x' * 40000);
    expect(result, isA<SendSent>());
  });

  test('parts over what the store keeps are refused with the skill', () async {
    await open(100000, partsBytes: 2000);
    await pick('é' * 2000);
    expect(await t.session.send('hi'), isA<SendSkillTooLarge>());
    expect(await stored(), isEmpty);
  });

  test('a skill with no tool goes out with the message', () async {
    await open(100000);
    final written = await t.container.read(skillOpsProvider).create((
      name: 'Talk',
      description: 'd',
      instructions: 'Only talk.',
      tools: const <String>[],
    ));
    t.container
        .read(composerSkillOverridesProvider.notifier)
        .choose(id(), SkillChoice.skill((written as SkillWritten).id));
    await t.sendAndWait('hi');
    expect(skillOf((await stored()).first.parts)!.tools, isEmpty);
  });

  test('the size check builds the request the round sends', () async {
    await open(100000);
    await t.container.read(aiInstructionsProvider.notifier).set('Be brief.');
    t.engine.rounds
      ..add(
        ScriptedRound.calls([
          {'id': 'c1', 'name': 'get_queue', 'args': <String, Object?>{}},
        ]),
      )
      ..add(ScriptedRound.reply('done'));
    await t.sendAndWait('what is queued');
    final written = await t.container.read(skillOpsProvider).create((
      name: 'DJ',
      description: 'd',
      instructions: 'Be a DJ.',
      tools: const ['get_queue'],
    ));
    t.container
        .read(composerSkillOverridesProvider.notifier)
        .choose(id(), SkillChoice.skill((written as SkillWritten).id));
    final checked = <ChatInputResult>[];
    debugOnSkillSizeCheck = checked.add;
    addTearDown(() => debugOnSkillSizeCheck = null);

    await t.sendAndWait('again');

    // Each request draws its own boundary.
    String fixed(Object input) =>
        jsonEncode(input).replaceAll(RegExp(r'k[0-9a-f]{10}'), 'k');
    final input = (checked.single as ChatInputBuilt).input;
    expect(fixed(input), fixed(t.engine.inputs.last));
    expect(fixed(input), allOf(contains('Be brief.'), contains('get_queue')));
    expect(fixed(input), contains('what is queued'));
  });

  test('a variable of the skill refused names its owner', () async {
    await open(100000);
    await pick('Say {{lyrics}}.');
    final result = await t.session.send('hi');
    expect((result as SendMissingData).skill?.name, 'DJ');
  });

  test('a variable of the field refused blames no skill', () async {
    await open(100000);
    await pick('Be a DJ.');
    final result = await t.session.send('{{lyrics}}');
    expect((result as SendMissingData).skill, isNull);
  });
}
