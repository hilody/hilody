import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/state/chat_view/composer_skill.dart';
import 'package:hilody/src/ai/state/chat_view/message_view.dart';
import 'package:hilody/src/ai/ui/composer/chip_labels.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/chat_list_harness.dart';
import 'support/chat_ui_support.dart';

SkillPart _skill(String name) => SkillPart(
  source: SkillSource.user,
  id: '1',
  name: name,
  tools: null,
  content: const [],
);

AiMessage _user(int id, {String? skill, List<AiPart> more = const []}) =>
    chatMessage(
      id,
      role: AiMessageRole.user,
      parts: [if (skill != null) _skill(skill), const TextPart('q'), ...more],
    );

AiMessage _answer(int id) =>
    chatMessage(id, parts: const [TextPart('a')], model: 'm1');

Finder _used(String name) => find.byWidgetPredicate(
  (w) => w is Tooltip && w.message == 'Skill used: $name',
);

void main() {
  test('an answer takes the skill of the message of its turn', () {
    final items = chatItemsOf([
      _answer(1),
      _user(2, skill: 'DJ'),
      _answer(3),
      _user(4),
      _answer(5),
    ], leadingSkillName: 'Before');
    expect(
      [for (final i in items.whereType<ChatAssistantItem>()) i.skillName],
      ['Before', 'DJ', null],
    );
  });

  testWidgets('the sent message and its answer name the skill', (t) async {
    final list = await pumpChatList(t);
    await list.setMessages(t, [
      _user(
        1,
        skill: 'DJ',
        more: const [ChipPart(kind: ChipKind.nowPlaying, label: '', ref: null)],
      ),
      _answer(2),
    ]);
    // The sent chip comes before the context chips.
    final chip = find.text('DJ').first;
    expect(
      t.getTopLeft(chip).dx,
      lessThan(
        t.getTopLeft(find.byIcon(chipIcon(ChipKind.nowPlaying)).first).dx,
      ),
    );
    expect(_used('DJ'), findsOneWidget);
  });

  testWidgets('a turn that starts above the window still names it', (t) async {
    final asked = <int?>[];
    final list = await pumpChatList(
      t,
      extra: [
        fakeLatestSkillProvider.overrideWithValue((_, before) async {
          asked.add(before);
          return before == 60 ? _skill('Window') : null;
        }),
      ],
    );
    await list.setMessages(t, [_answer(60), _user(61), _answer(62)]);
    await t.pump();
    await t.pump();
    expect(asked, contains(60));
    expect(_used('Window'), findsOneWidget);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('a long name is cut on one line at ${scale}x', (t) async {
      final long = 'Một tên skill rất dài ' * 6;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final list = await pumpChatList(t, size: const Size(400, 800));
      await list.setMessages(t, [_user(1, skill: long), _answer(2)]);
      for (final name in t.widgetList<Text>(find.text(long))) {
        expect((name.maxLines, name.overflow), (1, TextOverflow.ellipsis));
      }
      expect(find.text(long), findsNWidgets(2));
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('a big prompt chip sends with the chip kept', (t) async {
    final list = await pumpChatList(t);
    list.container.read(fakeSkillsProvider.notifier).set(const [
      AiSkill(id: '1', name: 'Talk', instructions: 'x', tools: []),
    ]);
    list.container
        .read(composerSkillOverridesProvider.notifier)
        .choose(1, const SkillChoice.skill('1'));
    await t.pump();
    await t.pump();
    await t.tap(find.byType(KPromptButton).first);
    await t.pump();
    expect(list.session.calls.where((c) => c.startsWith('send')), hasLength(1));
    expect(find.widgetWithText(KContextChip, 'Talk'), findsOneWidget);
  });
}
