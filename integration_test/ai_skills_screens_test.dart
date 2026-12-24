import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/domain/variables/variable_catalog.dart';
import 'package:hilody/src/ai/domain/variables/variable_filler.dart';
import 'package:hilody/src/ai/state/chat_send.dart';
import 'package:hilody/src/ai/state/chat_view/composer_skill.dart';
import 'package:hilody/src/ai/ui/composer/skill_slash.dart';
import 'package:hilody/src/ai/ui/message_time.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../test/ai/ui/support/chat_ui_support.dart';
import '../test/support/icon_button_finders.dart';
import 'support/ai_chat_harness.dart';

/// Skills in the AI chat, on both shells, light and dark, at 100 % and 200 %,
/// in Vietnamese, with the engine providers faked. Asserts state (finders),
/// never pixels; the screenshots are for comparing with
/// `mockups/*/08-ai-chat.html` by eye.
///
/// Not covered here: typing with a real keyboard (Gboard, Telex), what a real
/// provider does with the skill.
AiSkill _skill(
  String id,
  String name, {
  String description = 'Gợi ý nhạc theo tâm trạng',
  String instructions = 'Do it.',
}) => AiSkill(
  id: id,
  name: name,
  description: description,
  instructions: instructions,
);

const _longName = 'Giải nghĩa lời bài hát thật chi tiết';

final _dj = _skill('1', 'DJ tâm trạng');
final _skills = [
  _dj,
  _skill('2', _longName, description: 'Chia đoạn, giải từ khó ' * 4),
  _skill('3', 'Skill hỏng', instructions: '{{nope}}'),
  for (var i = 4; i <= 14; i++) _skill('$i', 'Skill số $i'),
];

SkillPart _sent(String name) => SkillPart(
  source: SkillSource.user,
  id: '1',
  name: name,
  tools: null,
  content: const [],
);

List<AiMessage> _history() => [
  chatMessage(
    1,
    role: AiMessageRole.user,
    parts: [_sent('Skill đã xoá'), const TextPart('Mưa chiều, nhẹ nhàng')],
  ),
  chatMessage(2, parts: const [TextPart('Đây là vài bài.')], model: 'm1'),
  chatMessage(
    3,
    role: AiMessageRole.user,
    parts: [
      _sent(_longName),
      const TextPart('Bài này nói gì?'),
      const ChipPart(kind: ChipKind.nowPlaying, label: '', ref: null),
    ],
  ),
  chatMessage(
    4,
    parts: const [TextPart('Bài hát kể về…')],
    model: 'claude-sonnet-4-5-20250929',
  ),
];

Future<void> _type(ChatUnderTest chat, String text) async {
  await chat.tester.enterText(find.byType(TextField), text);
  await chat.pump();
}

Future<void> _choose(ChatUnderTest chat, SkillChoice choice) async {
  chat.container
      .read(composerSkillOverridesProvider.notifier)
      .choose(1, choice);
  await chat.pump();
}

Future<void> _refuse(ChatUnderTest chat, SendResult result) async {
  chat.session.sendResult = result;
  await _type(chat, 'Đoạn điệp khúc nói gì?');
  await chat.tester.tap(byAnyIconButton('Gửi'));
  await chat.pump();
}

Finder _chip(String name) => find.widgetWithText(KContextChip, name);

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUp(binding.testTextInput.register);
  tearDown(binding.testTextInput.unregister);

  for (final brightness in Brightness.values) {
    for (final scale in const [1.0, 2.0]) {
      final look = '${brightness.name}-${(scale * 100).round()}';
      perShell('skills in the chat, $look', (tester, shell) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        final chat = await openChat(tester, shell);
        chat.container.read(fakeSkillsProvider.notifier).set(_skills);
        await chat.pump();
        Future<void> shot(String name) => chat.shot('$name-$look');

        await _type(chat, '/');
        expect(find.byType(KSuggestionList<AiSkill>), findsOneWidget);
        await shot('01-slash-many');
        await tester.drag(
          find.descendant(
            of: find.byType(KSuggestionList<AiSkill>),
            matching: find.byType(SingleChildScrollView),
          ),
          const Offset(0, -200),
        );
        await chat.pump();
        await shot('02-slash-scrolled');
        await _type(chat, '/dj');
        expect(find.byType(SkillSlashList), findsOneWidget);
        await shot('03-slash-match');
        await _type(chat, '/xyz');
        expect(find.text('Không có skill khớp “/xyz”.'), findsOneWidget);
        await shot('04-slash-no-match');
        await _type(chat, '');

        await tester.tap(
          byAnyIconButton('Chọn skill (hoặc gõ / trong ô nhập)'),
        );
        await tester.pumpAndSettle();
        expect(find.text('Không dùng skill'), findsOneWidget);
        await shot('05-picker');
        await tester.tap(find.text(_dj.name));
        await tester.pumpAndSettle();
        expect(_chip(_dj.name), findsOneWidget);
        await shot('06-chip');

        await _type(chat, 'mưa chiều');
        await tester.tap(byAnyIconButton('Gửi'));
        await chat.pump();
        expect(_chip(_dj.name), findsOneWidget);
        await shot('07-after-send');

        chat.session.setTurn(TurnState.streaming);
        await chat.pump();
        await shot('08-replying');
        chat.session.setTurn(TurnState.idle);
        await chat.pump();

        await tester.tap(byAnyIconButton('Bỏ skill ${_dj.name}'));
        await chat.pump();
        expect(_chip(_dj.name), findsNothing);
        await _type(chat, 'không skill');
        await tester.tap(byAnyIconButton('Gửi'));
        await chat.pump();
        expect(_chip(_dj.name), findsNothing);
        await shot('09-removed-then-sent');

        await _choose(chat, SkillChoice.skill(_dj.id));
        final owner = SkillOwner(
          conversationId: 1,
          skillId: _dj.id,
          name: _dj.name,
        );
        await _refuse(
          chat,
          SendMissingData([
            VariableIssue(
              const FillMissing(AiVariable.lyrics, 'none'),
              skillName: _dj.name,
            ),
          ], skill: owner),
        );
        expect(find.text('Bỏ skill'), findsOneWidget);
        await shot('10-missing-lyrics');
        await tester.tap(find.text('Bỏ skill'));
        await chat.pump();
        expect(_chip(_dj.name), findsNothing);
        await shot('11-notice-dropped');

        await _choose(chat, SkillChoice.skill(_dj.id));
        await _refuse(
          chat,
          SendOversize(
            const [AiVariable.queue],
            skillName: _dj.name,
            skill: owner,
          ),
        );
        await shot('12-queue-too-long');
        await _type(chat, '');
        await _refuse(chat, SendSkillTooLarge(owner));
        expect(find.textContaining('quá lớn so với giới hạn'), findsOneWidget);
        await shot('13-skill-too-large');

        // The chosen skill is deleted: no chip, no note.
        chat.container
            .read(fakeSkillsProvider.notifier)
            .set(_skills.sublist(1));
        await chat.pump();
        expect(_chip(_dj.name), findsNothing);
        expect(find.textContaining('quá lớn so với giới hạn'), findsNothing);
        await shot('14-deleted-while-chosen');

        await _type(chat, '');
        await chat.messages(_history());
        expect(find.text('Skill đã xoá'), findsWidgets);
        expect(tester.takeException(), isNull);
        await shot('15-sent-and-footer');
        await tester.tap(find.byType(MessageTime).last);
        await chat.pump();
        expect(tester.takeException(), isNull);
        await shot('17-footer-time-open');
      });
    }
  }

  perShell('a skill taken off comes back after a restart', (
    tester,
    shell,
  ) async {
    final chat = await openChat(
      tester,
      shell,
      extra: [
        fakeLatestSkillProvider.overrideWithValue(
          (_, _) async => _sent(_dj.name),
        ),
      ],
    );
    chat.container.read(fakeSkillsProvider.notifier).set(_skills);
    await chat.pump();
    expect(_chip(_dj.name), findsOneWidget);
    await _choose(chat, SkillChoice.none);
    expect(_chip(_dj.name), findsNothing);
    // The choice lives in memory only.
    chat.container.invalidate(composerSkillOverridesProvider);
    await chat.pump();
    expect(_chip(_dj.name), findsOneWidget);
    await chat.shot('16-back-after-restart');
  });
}
