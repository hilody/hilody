import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/ai/domain/variables/fill_issue.dart';
import 'package:hilody/src/ai/domain/variables/variable_catalog.dart';
import 'package:hilody/src/ai/state/chat_send.dart';
import 'package:hilody/src/ai/state/chat_view/composer_skill.dart';
import 'package:hilody/src/ai/state/chat_view/composer_view.dart';
import 'package:hilody/src/ai/state/chat_view/message_view.dart';
import 'package:hilody/src/ai/ui/composer/chat_notice_card.dart';
import 'package:hilody/src/ai/ui/composer/chip_labels.dart';
import 'package:hilody/src/ai/ui/message_time.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/icon_button_finders.dart';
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

Future<void> _loadNunito() async {
  final loader = FontLoader('Nunito');
  for (final face in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    final file = File('assets/fonts/Nunito-$face.ttf');
    if (!file.existsSync()) continue;
    loader.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
  }
  await loader.load();
}

final l10n = lookupAppLocalizations(const Locale('en'));

void main() {
  setUpAll(_loadNunito);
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
    // The name leads the words; the chip no word names stays under them.
    expect(find.text('/DJ q', findRichText: true), findsOneWidget);
    expect(find.byIcon(chipIcon(ChipKind.nowPlaying)), findsOneWidget);
    // Only at the foot of the answer, no longer under the message too.
    expect(find.text('DJ'), findsOneWidget);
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
    testWidgets('a long name wraps in the bubble and is cut under the answer '
        'at ${scale}x', (t) async {
      final long = 'Một tên skill rất dài ' * 6;
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final list = await pumpChatList(t, size: const Size(400, 800));
      await list.setMessages(t, [_user(1, skill: long), _answer(2)]);
      for (final name in t.widgetList<Text>(find.text(long))) {
        expect((name.maxLines, name.overflow), (1, TextOverflow.ellipsis));
      }
      expect(find.text(long), findsOneWidget);
      expect(find.text('/$long q', findRichText: true), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  for (final width in [320.0, 360.0, 400.0]) {
    for (final scale in [1.0, 1.3, 1.45, 2.0]) {
      testWidgets('the footer fits ${width.toInt()} at ${scale}x', (t) async {
        const model = 'claude-sonnet-4-5-20250929';
        const long = 'Giải nghĩa lời bài hát thật là chi tiết.';
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final list = await pumpChatList(t, size: Size(width, 800));
        await list.setMessages(t, [
          _user(1, skill: long),
          chatMessage(2, parts: const [TextPart('a')], model: model),
        ]);
        void fits() {
          expect(t.takeException(), isNull);
          final footer = find.ancestor(
            of: _used(long),
            matching: find.byType(Wrap),
          );
          final left = t.getTopLeft(footer.first).dx;
          for (final dot in find.text(' · ').evaluate()) {
            final box = dot.renderObject! as RenderBox;
            expect(box.localToGlobal(Offset.zero).dx, greaterThan(left));
          }
          final name = t.widget<Text>(
            find.descendant(of: _used(long), matching: find.text(long)),
          );
          expect((name.maxLines, name.overflow), (1, TextOverflow.ellipsis));
        }

        fits();
        await t.tap(find.byType(MessageTime).last);
        await t.pump();
        fits();
      });
    }
  }

  // 640 and, with the keyboard open, 380 high, under a 56 app bar.
  for (final (height, scale) in [(640.0, 2.0), (380.0, 1.0)]) {
    for (final messages in [false, true]) {
      testWidgets('a skill note fits 320x${height.toInt()} at ${scale}x'
          '${messages ? ' under messages' : ''}', (t) async {
        const long = 'Giải nghĩa lời bài hát thật là chi tiết.';
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final list = await pumpChatList(t, size: Size(320, height - 56));
        if (messages) await list.setMessages(t, [_user(1), _answer(2)]);
        list.container.read(fakeSkillsProvider.notifier).set(const [
          AiSkill(id: '1', name: long, instructions: 'x'),
        ]);
        list.container
            .read(composerSkillOverridesProvider.notifier)
            .choose(1, const SkillChoice.skill('1'));
        await t.pump();
        await t.pump();
        list.container
            .read(composerSendNoticeProvider.notifier)
            .set(
              const NoticeMissingData(
                [
                  VariableIssue(
                    FillMissing(AiVariable.lyrics, 'none'),
                    skillName: long,
                  ),
                ],
                skill: SkillOwner(conversationId: 1, skillId: '1', name: long),
              ),
            );
        await t.pumpAndSettle();

        expect(find.byType(ChatNoticeCard), findsOneWidget);
        expect(t.takeException(), isNull);
        final window = Offset.zero & Size(320, height - 56);
        for (final kept in [
          find.byType(TextField),
          byAnyIconButton(l10n.aiChatSend),
        ]) {
          expect(window.contains(t.getCenter(kept)), isTrue);
        }
        // What does not fit is reached by scrolling.
        await t.drag(
          find.byType(ChatNoticeCard),
          const Offset(0, 400),
          warnIfMissed: false,
        );
        await t.pumpAndSettle();
        final above = Scrollable.of(
          t.element(
            find.descendant(
              of: find.byType(ChatNoticeCard),
              matching: find.byType(KMinTextRow),
            ),
          ),
        );
        expect(above.position.pixels, 0);
        if (above.position.maxScrollExtent > 0) {
          await t.dragFrom(
            t.getRect(find.byWidget(above.widget)).center,
            const Offset(0, -400),
          );
          await t.pumpAndSettle();
          expect(above.position.pixels, greaterThan(0));
        }
      });
    }
  }

  testWidgets('the pointer over an answer with a skill moves nothing', (
    t,
  ) async {
    final list = await pumpChatList(t);
    await list.setMessages(t, [
      _user(1, skill: 'Giải nghĩa lời bài hát'),
      chatMessage(
        2,
        parts: const [TextPart('a')],
        model: 'claude-sonnet-4-5-20250929',
      ),
    ]);
    final time = find.byType(MessageTime).last;
    final width = t.getSize(time).width;
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: t.getCenter(find.text('a')));
    await t.pumpAndSettle();
    expect(t.getSize(time).width, width);
    // An answer without a skill opens as before.
    await list.setMessages(t, [_user(3), _answer(4)]);
    await mouse.moveTo(t.getCenter(find.text('q')));
    await t.pumpAndSettle();
    await mouse.moveTo(t.getCenter(find.text('a')));
    await t.pumpAndSettle();
    expect(t.getSize(find.byType(MessageTime).last).width, greaterThan(width));
  });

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
    expect(
      t.widget<TextField>(find.byType(TextField)).controller!.text,
      '/Talk ',
    );
  });
}
