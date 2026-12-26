import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/domain/output/chat_readiness.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/domain/skills/store_skill.dart';
import 'package:hilody/src/ai/domain/variables/variable_catalog.dart';
import 'package:hilody/src/ai/domain/variables/variable_filler.dart';
import 'package:hilody/src/ai/domain/variables/variable_values.dart';
import 'package:hilody/src/ai/state/chat_attachments.dart';
import 'package:hilody/src/ai/state/chat_send.dart';
import 'package:hilody/src/ai/state/chat_view/composer_inputs.dart';
import 'package:hilody/src/ai/state/chat_view/composer_skill.dart';
import 'package:hilody/src/ai/state/chat_view/composer_view.dart';
import 'package:hilody/src/ai/ui/ai_settings_link.dart';
import 'package:hilody/src/ai/ui/composer/composer_notice.dart';
import 'package:hilody/src/ai/ui/composer/skill_slash.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/playback/state/player_ready.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/icon_button_finders.dart';
import '../support/chat_ui_support.dart';
import 'composer_harness.dart';

const _phone = Size(400, 800);

final l10n = lookupAppLocalizations(const Locale('en'));

AiSkill _skill(
  String id,
  String name, {
  String description = '',
  String instructions = 'Do it.',
  bool showInSlash = true,
}) => AiSkill(
  id: id,
  name: name,
  description: description,
  instructions: instructions,
  showInSlash: showInSlash,
);

final _run = _skill('1', 'Nhạc chạy bộ', description: 'Nhịp nhanh');
final _clean = _skill('2', 'Dọn hàng đợi', description: 'Bỏ bài nhạc trùng');
final _broken = _skill('3', 'Hỏng nhạc', instructions: 'Say {{nope}}.');
final _hidden = _skill('4', 'Ẩn nhạc', showInSlash: false);
final _all = [_run, _clean, _broken, _hidden];

/// Counts the reads of its instructions, which only validating makes.
class _Counted extends AiSkill {
  _Counted() : super(id: 'c', name: 'dj', instructions: 'Do it.');

  int reads = 0;

  @override
  String get instructions {
    reads++;
    return super.instructions;
  }
}

StoreSkill _installed(
  String id,
  String name, {
  required String author,
  bool showInSlash = true,
}) => StoreSkill(
  skill: AiSkill(
    id: id,
    source: SkillSource.store,
    name: name,
    author: author,
    description: 'About',
    instructions: 'Do it.',
    tools: const [],
    showInSlash: showInSlash,
  ),
  skillId: id,
  repoUrl: 'r',
  version: 1,
  size: 1,
  sha256: 'h',
);

class _Song extends Notifier<int> {
  @override
  int build() => 0;

  void next() => state++;
}

Future<ComposerSetup> _pump(
  WidgetTester tester, {
  Size size = const Size(1280, 800),
  List<AiSkill>? skills,
}) async {
  final setup = await pumpComposer(tester, size: size);
  setup.container.read(fakeSkillsProvider.notifier).set(skills ?? _all);
  await tester.pump();
  return setup;
}

/// Lets the floating list open or close.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _type(WidgetTester tester, String text) async {
  await typeInComposer(tester, text);
  await _settle(tester);
}

Finder _row(String name) => find.descendant(
  of: find.byType(KSuggestionList<AiSkill>),
  matching: find.text(name),
);

SkillChoice? _choice(ComposerSetup s) =>
    s.container.read(composerSkillOverridesProvider)[1];

Future<void> _choose(ComposerSetup s, AiSkill skill) async {
  s.container
      .read(composerSkillOverridesProvider.notifier)
      .choose(1, SkillChoice.skill(skill.id));
  await s.tester.pump();
  await s.tester.pump();
}

Finder _chip(String name) => find.widgetWithText(KContextChip, name);

void main() {
  group('the "/" matcher', () {
    TextEditingValue value(String text, {int? caret, TextRange? composing}) =>
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: caret ?? text.length),
          composing: composing ?? TextRange.empty,
        );

    test('takes the "/word" before the caret, whatever follows it', () {
      expect(slashQuery(value('/')), '');
      expect(slashQuery(value('/pl')), 'pl');
      expect(slashQuery(value('/pl x')), isNull);
      expect(slashQuery(value(' /pl')), isNull);
      expect(slashQuery(value('a/pl')), isNull);
      expect(slashQuery(value('/pl', caret: 1)), '');
      expect(slashQuery(value('/plmưa chiều', caret: 3)), 'pl');
      expect(slashQuery(value('/pl mưa', caret: 4)), isNull);
      expect(slashQuery(value('/pl x', caret: 5)), isNull);
      expect(slashQuery(value('/pl', caret: 0)), isNull);
    });

    test('counts the text still being composed', () {
      expect(
        slashQuery(value('/pl', composing: const TextRange(start: 1, end: 3))),
        'pl',
      );
    });

    test('finds by name, by the slug of the name, then by description', () {
      List<String> names(String q) => [
        for (final s in slashMatches([_clean, _run, _hidden], q)) s.name,
      ];
      for (final q in ['nhạc-chạy', 'nhac-', 'nhac-chay', 'Nhạc-Chạy']) {
        expect(names(q), [_run.name], reason: q);
      }
      // The name match first, the description match after; "Ẩn" is hidden.
      expect(names('nhạc'), [_run.name, _clean.name]);
    });

    test('a name with no letter is not found by its stand-in slug', () {
      expect(slashMatches([_skill('9', '!!!')], 'skill-'), isEmpty);
    });
  });

  testWidgets('typing "/" lists the skills; a tap makes the chip', (t) async {
    final s = await _pump(t, size: _phone);
    await _type(t, '/nhac');

    expect(find.text('Skill · “/nhac”'), findsOneWidget);
    expect(_row(_run.name), findsOneWidget);
    expect(_row(_hidden.name), findsNothing);
    expect(_row('Bad variable · fix it in Settings'), findsOneWidget);

    await t.tap(_row(_broken.name));
    await t.pump();
    expect(_choice(s), isNull);

    await t.tap(_row(_run.name));
    await t.pump();
    await t.pump();
    expect(s.controller.text, isEmpty);
    expect(_choice(s), SkillChoice.skill(_run.id));
    expect(_chip(_run.name), findsOneWidget);
    expect(s.sends, isEmpty);
  });

  testWidgets('"/" lists both kinds; a shared name shows the author', (
    t,
  ) async {
    final s = await _pump(t, size: _phone, skills: [_run]);
    s.container.read(fakeStoreSkillsProvider.notifier).set([
      _installed('s1', 'nhac chay bo', author: 'minhtune'),
      _installed('s2', 'Nhạc đêm', author: 'lan'),
      _installed('s3', 'Nhạc ẩn', author: 'lan', showInSlash: false),
    ]);
    await t.pump();
    await _type(t, '/nhac');

    expect(_row('minhtune · About'), findsOneWidget);
    expect(_row(_run.description), findsOneWidget);
    expect(_row('About'), findsOneWidget);
    expect(_row('Nhạc ẩn'), findsNothing);

    await t.tap(byAnyIconButton(l10n.aiChatSkillButtonTooltip));
    await t.pumpAndSettle();
    expect(find.text('Nhạc ẩn'), findsOneWidget);
    expect(find.text('minhtune · About'), findsWidgets);
  });

  testWidgets('text an input method is composing filters the list', (t) async {
    await _pump(t, size: _phone);
    await t.showKeyboard(find.byType(TextField));
    t.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '/nhac',
        selection: TextSelection.collapsed(offset: 5),
        composing: TextRange(start: 1, end: 5),
      ),
    );
    await _settle(t);
    expect(_row(_run.name), findsOneWidget);
  });

  testWidgets('"/" in front of a draft paints only the "/word" and keeps '
      'the underline of the input method', (t) async {
    final s = await _pump(t, size: _phone);
    await t.showKeyboard(find.byType(TextField));
    t.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '/nhacmưa chiều',
        selection: TextSelection.collapsed(offset: 5),
        composing: TextRange(start: 1, end: 8),
      ),
    );
    await _settle(t);
    expect(_row(_run.name), findsOneWidget);

    final context = t.element(find.byType(EditableText));
    final pieces = s.controller
        .buildTextSpan(context: context, withComposing: true)
        .children!
        .cast<TextSpan>();
    final primary = Theme.of(context).colorScheme.primary;
    expect(
      [
        for (final p in pieces)
          (p.text, p.style?.color == primary, p.style?.decoration),
      ],
      [
        ('/', true, null),
        ('nhac', true, TextDecoration.underline),
        ('mưa', false, TextDecoration.underline),
        (' chiều', false, null),
      ],
    );

    await t.tap(_row(_run.name));
    await t.pump();
    await t.pump();
    expect(s.controller.text, 'mưa chiều');
    expect(s.controller.selection, const TextSelection.collapsed(offset: 0));
    expect(_choice(s), SkillChoice.skill(_run.id));
  });

  testWidgets('"/" wins over the variable list', (t) async {
    await _pump(t);
    await _type(t, '/{{ti');
    expect(find.byType(KSuggestionList<AiSkill>), findsOneWidget);
    expect(find.byType(KSuggestionList<AiVariable>), findsNothing);
    await _type(t, '/ x {{ti');
    expect(find.byType(KSuggestionList<AiVariable>), findsNothing);
  });

  testWidgets('desktop: arrows skip the broken row, Enter and Tab choose', (
    t,
  ) async {
    final s = await _pump(t);
    await _type(t, '/nhac');
    // Run, then (by description) Clean; Broken is between them by name.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    await pressEnter(t);
    expect(_choice(s), SkillChoice.skill(_clean.id));
    expect(s.sends, isEmpty);

    await _type(t, '/nhac');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
    expect(_choice(s), SkillChoice.skill(_clean.id));
    expect(s.controller.text, isEmpty);
  });

  testWidgets('desktop: Esc closes the list and keeps the text', (t) async {
    final s = await _pump(t);
    await _type(t, '/nhac');
    // The chat behind the list goes back only for an Esc nobody claimed.
    var back = 0;
    bool goBack(KeyEvent event) {
      if (event is KeyDownEvent) KEscClaim.later(event, () => back++);
      return false;
    }

    HardwareKeyboard.instance.addHandler(goBack);
    addTearDown(() => HardwareKeyboard.instance.removeHandler(goBack));
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(t);
    expect(back, 0);
    expect(find.byType(KSuggestionList<AiSkill>), findsNothing);
    expect(s.controller.text, '/nhac');
  });

  testWidgets('desktop: Enter on a list with no usable row sends nothing', (
    t,
  ) async {
    final s = await _pump(t, skills: [_broken]);
    await _type(t, '/');
    await pressEnter(t);
    expect(s.sends, isEmpty);
    expect(s.controller.text, '/');
  });

  testWidgets('desktop: a held Enter does not send', (t) async {
    final s = await _pump(t);
    s.container
        .read(chatAttachmentsProvider.notifier)
        .attach(
          const ChipPart(kind: ChipKind.nowPlaying, label: '', ref: null),
        );
    await _type(t, '/nhac');
    await t.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await t.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    await t.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(_choice(s), SkillChoice.skill(_run.id));
    expect(s.sends, isEmpty);
  });

  testWidgets('desktop: the marked row is kept by skill', (t) async {
    final s = await _pump(t);
    await _type(t, '/nhac');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    // A skill is added above the marked one.
    s.container.read(fakeSkillsProvider.notifier).set([
      _skill('0', 'Một nhạc'),
      ..._all,
    ]);
    await t.pump();
    await t.pump();
    await pressEnter(t);
    expect(_choice(s), SkillChoice.skill(_clean.id));
  });

  testWidgets('desktop: a marked row that is gone marks the first', (t) async {
    final s = await _pump(t);
    await _type(t, '/nhac');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    s.container.read(fakeSkillsProvider.notifier).set([
      _run,
      _skill('5', 'Nhạc năm'),
      _broken,
    ]);
    await t.pump();
    await t.pump();
    await pressEnter(t);
    expect(_choice(s), SkillChoice.skill(_run.id));
  });

  testWidgets('a key in "/" does not validate the skills again', (t) async {
    final counted = _Counted();
    await _pump(t, skills: [counted]);
    await _type(t, '/');
    final reads = counted.reads;
    await _type(t, '/d');
    await _type(t, '/dj');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(counted.reads, reads);
  });

  testWidgets('leaving the field closes the list', (t) async {
    await _pump(t);
    await _type(t, '/');
    FocusManager.instance.primaryFocus!.unfocus();
    await t.pump();
    await _settle(t);
    expect(find.byType(KSuggestionList<AiSkill>), findsNothing);
  });

  testWidgets('a field locked by a gone plugin has no list', (t) async {
    final s = await _pump(t);
    await _type(t, '/');
    s.container
        .read(fakeChatReadinessProvider.notifier)
        .set(const ChatPluginRemoved());
    await _settle(t);
    expect(find.byType(KSuggestionList<AiSkill>), findsNothing);
  });

  testWidgets('a skill that asks for {{input}} cannot be chosen', (t) async {
    final s = await _pump(
      t,
      skills: [_skill('5', 'Cần chữ', instructions: 'Say {{input}}.')],
    );
    await _type(t, '/');
    expect(_row('Bad variable · fix it in Settings'), findsOneWidget);
    await t.tap(_row('Cần chữ'));
    await t.pump();
    expect(_choice(s), isNull);
  });

  testWidgets('desktop: Enter with no match sends the text', (t) async {
    final s = await _pump(t);
    await _type(t, '/xyz');
    expect(find.text('No skill matches “/xyz”.'), findsOneWidget);
    expect(find.text('Enter sends as a message · Esc close'), findsOneWidget);
    await pressEnter(t);
    expect(s.sends, ['send /xyz']);
  });

  testWidgets('phone: the Enter of the keyboard chooses nothing', (t) async {
    final s = await _pump(t, size: _phone);
    await _type(t, '/nhac');
    final list = find.byType(KSuggestionList<AiSkill>);
    expect(t.widget<KSuggestionList<AiSkill>>(list).selected, isNull);
    await pressEnter(t);
    expect(_choice(s), isNull);
    // Also with a row an arrow key tinted.
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    await pressEnter(t);
    expect(_choice(s), isNull);
    expect(s.sends, isEmpty);
  });

  testWidgets('phone: Enter stays a new line with no usable row', (t) async {
    await _pump(t, size: _phone, skills: [_broken]);
    await _type(t, '/');
    // Not taken by the list, so the field gets it.
    expect(await t.sendKeyEvent(LogicalKeyboardKey.enter), isFalse);
  });

  testWidgets('the list button opens the Skill page', (t) async {
    final s = await _pump(t);
    await _type(t, '/');
    await t.tap(find.text('Manage skills'));
    await t.pump();
    expect(s.host.calls, ['openSettings /settings/ai/skills']);
    await _settle(t);
    expect(find.byType(KSuggestionList<AiSkill>), findsNothing);
  });

  testWidgets('the store button opens the skill store', (t) async {
    final s = await _pump(t);
    await _type(t, '/');
    await t.tap(find.text('Find in the store'));
    await t.pump();
    expect(s.host.calls, ['openSettings $aiSettingsSkillStoreLocation']);
    await _settle(t);
    expect(find.byType(KSuggestionList<AiSkill>), findsNothing);
  });

  testWidgets('a running turn closes the list and locks the button', (t) async {
    final s = await _pump(t);
    await _choose(s, _run);
    await _type(t, '/nhac');
    s.session.setTurn(TurnState.streaming);
    await _settle(t);

    expect(find.byType(KSuggestionList<AiSkill>), findsNothing);
    expect(
      t
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, KIcons.skillSlash),
          )
          .onPressed,
      isNull,
    );
    // The × of the chip still works.
    await t.tap(byAnyIconButton('Remove skill ${_run.name}'));
    await t.pump();
    await t.pump();
    expect(_choice(s), SkillChoice.none);
    expect(_chip(_run.name), findsNothing);
  });

  testWidgets('the button says which skill is on', (t) async {
    final s = await _pump(t);
    expect(byAnyIconButton(l10n.aiChatSkillButtonTooltip), findsOneWidget);
    await _choose(s, _run);
    expect(
      byAnyIconButton(l10n.aiChatSkillButtonActive(_run.name)),
      findsOneWidget,
    );
  });

  testWidgets('a gone plugin draws no skill button; the hint names "/"', (
    t,
  ) async {
    final s = await _pump(t, size: _phone);
    final field = t.widget<TextField>(find.byType(TextField));
    expect(field.decoration!.hintText, contains('/ to choose a skill'));
    expect(field.decoration!.hintMaxLines, 1);
    s.container
        .read(fakeChatReadinessProvider.notifier)
        .set(const ChatPluginRemoved());
    await t.pump();
    expect(find.byIcon(KIcons.skillSlash), findsNothing);
  });

  testWidgets('the picker lists every skill and "no skill"', (t) async {
    final s = await _pump(t, size: _phone);
    await t.tap(byAnyIconButton(l10n.aiChatSkillButtonTooltip));
    await t.pumpAndSettle();

    expect(find.text('No skill'), findsOneWidget);
    expect(find.text(_hidden.name), findsOneWidget);
    expect(find.text(l10n.aiChatSkillButton), findsOneWidget);
    expect(find.text(l10n.aiChatSkillPickerCaption), findsOneWidget);
    List<String> chosenRows() => [
      for (final row in t.widgetList<SelectionRow>(find.byType(SelectionRow)))
        if (row.selected) ((row.title as Text).data ?? ''),
    ];
    expect(chosenRows(), ['No skill']);
    expect(find.text('Bad variable · fix it in Settings'), findsOneWidget);
    await t.tap(find.text(_broken.name));
    await t.pumpAndSettle();
    expect(find.text('No skill'), findsOneWidget);

    await t.tap(find.text(_hidden.name));
    await t.pumpAndSettle();
    expect(_choice(s), SkillChoice.skill(_hidden.id));

    await t.tap(byAnyIconButton(l10n.aiChatSkillButtonActive(_hidden.name)));
    await t.pumpAndSettle();
    expect(
      [
        for (final row in t.widgetList<SelectionRow>(find.byType(SelectionRow)))
          if (row.selected) (row.title as Text).data,
      ],
      [_hidden.name],
    );
    await t.tap(find.text('No skill'));
    await t.pumpAndSettle();
    expect(_choice(s), SkillChoice.none);

    await t.tap(byAnyIconButton(l10n.aiChatSkillButtonTooltip));
    await t.pumpAndSettle();
    await t.tap(find.text('Manage skills…'));
    await t.pumpAndSettle();
    expect(s.host.calls, ['openSettings /settings/ai/skills']);
  });

  testWidgets('the skill chip is first, and gone while the field is locked', (
    t,
  ) async {
    final s = await _pump(t);
    s.container
        .read(chatAttachmentsProvider.notifier)
        .attach(
          const ChipPart(kind: ChipKind.nowPlaying, label: '', ref: null),
        );
    await _choose(s, _run);
    expect(
      t.widgetList<KContextChip>(find.byType(KContextChip)).first.tone,
      KContextChipTone.skill,
    );
    s.container
        .read(fakeChatReadinessProvider.notifier)
        .set(const ChatPluginRemoved());
    await t.pump();
    expect(_chip(_run.name), findsNothing);
  });

  testWidgets('a long name is cut on one line', (t) async {
    final long = _skill('8', 'Một tên skill rất dài ' * 6);
    final s = await _pump(t, size: _phone, skills: [long]);
    await _choose(s, long);
    final label = t.widget<Text>(find.text(long.name));
    expect((label.maxLines, label.overflow), (1, TextOverflow.ellipsis));
    expect(t.takeException(), isNull);
  });

  testWidgets('another chat never shows the skill of the one before', (
    t,
  ) async {
    final held = Completer<SkillPart?>();
    final s = await pumpComposer(
      t,
      overrides: [
        fakeLatestSkillProvider.overrideWithValue(
          (id, _) => id == 1
              ? Future.value(
                  const SkillPart(
                    source: SkillSource.user,
                    id: '1',
                    name: 'x',
                    tools: null,
                    content: [],
                  ),
                )
              : held.future,
        ),
      ],
    );
    s.container.read(fakeSkillsProvider.notifier).set(_all);
    await t.pump();
    await t.pump();
    expect(_chip(_run.name), findsOneWidget);

    await s.session.open(2);
    await t.pump();
    expect(_chip(_run.name), findsNothing);
    expect(byAnyIconButton(l10n.aiChatSkillButtonTooltip), findsOneWidget);
    held.complete(null);
    await t.pump();
    expect(_chip(_run.name), findsNothing);
  });

  testWidgets('nothing is sent while the skill is read', (t) async {
    final held = Completer<SkillPart?>();
    final s = await pumpComposer(
      t,
      promptChips: true,
      overrides: [
        fakeLatestSkillProvider.overrideWithValue((_, _) => held.future),
      ],
    );
    await _type(t, 'hỏi');
    await pressEnter(t);
    await t.tap(byAnyIconButton('Send'), warnIfMissed: false);
    await t.tap(find.byType(KChip).first, warnIfMissed: false);
    await t.pump();
    expect(s.sends, isEmpty);
    expect(s.controller.text, 'hỏi');

    held.complete(null);
    await t.pump();
    await t.pump();
    await pressEnter(t);
    expect(s.sends, ['send hỏi']);
  });

  group('a note about the skill', () {
    SkillOwner owner(AiSkill s, {int chat = 1}) =>
        SkillOwner(conversationId: chat, skillId: s.id, name: s.name);

    SendResult missingLyrics(AiSkill s) => SendMissingData([
      VariableIssue(
        const FillMissing(AiVariable.lyrics, 'no lyrics'),
        skillName: s.name,
      ),
    ], skill: owner(s));

    final notice = find.textContaining('but the playing song has no lyrics');

    Future<ComposerSetup> refused(WidgetTester t, {SendResult? result}) async {
      final s = await _pump(t);
      await _choose(s, _run);
      s.session.sendResult = result ?? missingLyrics(_run);
      await _type(t, 'hỏi');
      await pressEnter(t);
      await t.pump();
      return s;
    }

    KContextChip chip(WidgetTester t) =>
        t.widget<KContextChip>(_chip(_run.name));

    testWidgets('names it, offers [Bỏ skill], strikes the chip and lets '
        'Send try again', (t) async {
      final s = await refused(t);
      expect(
        find.text(
          'Skill ${_run.name} needs {{lyrics}} but the playing song has no '
          'lyrics. Nothing was sent; your text is still here.',
        ),
        findsOneWidget,
      );
      expect(find.text('Find lyrics for this song'), findsOneWidget);
      expect(byAnyIconButton(l10n.aiChatNoticeDismiss), findsNothing);
      expect(chip(t).state, KContextChipState.struck);
      expect(s.container.read(composerViewProvider).canSend, isTrue);

      await t.tap(find.text('Remove skill'));
      await t.pump();
      await t.pump();
      expect(_choice(s), SkillChoice.none);
      expect(notice, findsNothing);
      expect(s.controller.text, 'hỏi');
    });

    for (final (variable, reason, words) in [
      (AiVariable.lyrics, nothingPlaying, 'but nothing is playing'),
      (AiVariable.album, 'the song has no album', 'has no such value'),
      (AiVariable.artist, playingSongUnavailable, 'cannot read the playing'),
    ]) {
      testWidgets('says why {{${variable.name}}} is missing', (t) async {
        await refused(
          t,
          result: SendMissingData([
            VariableIssue(FillMissing(variable, reason), skillName: _run.name),
          ], skill: owner(_run)),
        );
        expect(find.textContaining(words), findsOneWidget);
        expect(find.text('Find lyrics for this song'), findsNothing);
      });

      testWidgets('says why the field lacks {{${variable.name}}}', (t) async {
        await refused(
          t,
          result: SendMissingData([
            VariableIssue(FillMissing(variable, reason)),
          ]),
        );
        expect(
          find.text(switch (reason) {
            nothingPlaying => l10n.aiChatNoticeMissingPlaying('{{lyrics}}'),
            playingSongUnavailable => l10n.aiChatNoticeMissingUnavailable(
              '{{artist}}',
            ),
            _ => l10n.aiChatNoticeMissingValue('{{album}}'),
          }),
          findsOneWidget,
        );
        expect(find.text('Find lyrics for this song'), findsNothing);
      });
    }

    for (final (what, result) in [
      ('a missing value', missingLyrics(_run)),
      ('a skill too large', SendSkillTooLarge(owner(_run))),
      (
        'a long value',
        SendOversize(
          const [AiVariable.queue],
          skillName: _run.name,
          skill: owner(_run),
        ),
      ),
    ]) {
      testWidgets('the name is bold in the note about $what', (t) async {
        await refused(t, result: result);
        expect(
          t.widget<KInlineNotice>(find.byType(KInlineNotice)).emphasis,
          _run.name,
        );
      });
    }

    testWidgets('does not paint the same variable in the field', (t) async {
      await _pump(t);
      expect(
        missingVariableNames(
          NoticeMissingData([
            const VariableIssue(
              FillMissing(AiVariable.lyrics, 'none'),
              skillName: 'DJ',
            ),
            const VariableIssue(FillMissing(AiVariable.queue, 'empty')),
          ]),
        ),
        {'queue'},
      );
    });

    for (final (what, result) in [
      (
        'a long queue',
        SendOversize(
          const [AiVariable.queue],
          skillName: _run.name,
          skill: owner(_run),
        ),
      ),
      ('a skill too large', SendSkillTooLarge(owner(_run))),
    ]) {
      testWidgets('[Bỏ skill] works on the note about $what', (t) async {
        final s = await refused(t, result: result);
        await t.tap(find.text('Remove skill'));
        await t.pump();
        await t.pump();
        await t.pump();
        expect(_choice(s), SkillChoice.none);
        expect(find.byType(KInlineNotice), findsNothing);
      });
    }

    testWidgets('its second button finds the lyrics', (t) async {
      var asked = 0;
      final s = await pumpComposer(
        t,
        overrides: [chatFindLyricsProvider.overrideWithValue((_) => asked++)],
      );
      s.container.read(fakeSkillsProvider.notifier).set(_all);
      await _choose(s, _run);
      s.session.sendResult = missingLyrics(_run);
      await _type(t, 'hỏi');
      await pressEnter(t);
      await t.pump();
      await t.tap(find.text('Find lyrics for this song'));
      expect(asked, 1);
    });

    testWidgets('its second button opens the AI tools', (t) async {
      final s = await refused(
        t,
        result: SendMissingData([
          VariableIssue(
            const FillGroupOff(AiVariable.queue),
            skillName: _run.name,
          ),
        ], skill: owner(_run)),
      );
      await t.tap(find.text(l10n.aiChatActionAiSettings));
      expect(s.host.calls, ['openSettings $aiSettingsToolsLocation']);
    });

    testWidgets('says the queue is empty', (t) async {
      await refused(
        t,
        result: SendMissingData([
          VariableIssue(
            const FillMissing(AiVariable.queue, 'the queue is empty'),
            skillName: _run.name,
          ),
        ], skill: owner(_run)),
      );
      expect(
        find.text(l10n.aiChatSkillNoticeQueue(_run.name, '{{queue}}')),
        findsOneWidget,
      );
    });

    testWidgets('a note of the field stays when the song changes', (t) async {
      final song = NotifierProvider<_Song, int>(_Song.new);
      final s = await pumpComposer(
        t,
        overrides: [
          chatLoadedSongProvider.overrideWith((ref) => ref.watch(song)),
        ],
      );
      await _type(t, 'hỏi');
      s.session.sendResult = const SendMissingData([
        VariableIssue(FillMissing(AiVariable.lyrics, 'no lyrics')),
      ]);
      await pressEnter(t);
      await t.pump();
      s.container.read(song.notifier).next();
      await t.pump();
      await t.pump();
      expect(s.container.read(composerSendNoticeProvider), isNotNull);
    });

    testWidgets('a note set meanwhile is not the one dropped', (t) async {
      final song = NotifierProvider<_Song, int>(_Song.new);
      final s = await pumpComposer(
        t,
        overrides: [
          chatLoadedSongProvider.overrideWith((ref) => ref.watch(song)),
        ],
      );
      s.container.read(fakeSkillsProvider.notifier).set(_all);
      await _choose(s, _run);
      final notes = s.container.read(composerSendNoticeProvider.notifier);
      notes.set(NoticeSkillTooLarge(owner(_run)));
      s.container.read(song.notifier).next();
      // Runs the listener now; its write waits for a microtask.
      s.container.read(chatLoadedSongProvider);
      notes.set(const NoticeSendFailed());
      await t.pump();
      await t.pump();
      expect(
        s.container.read(composerSendNoticeProvider),
        isA<NoticeSendFailed>(),
      );
    });

    test('the loaded song follows the player', () async {
      final now = StreamController<NowPlaying>();
      final c = ProviderContainer(
        overrides: [
          playerCreatedProvider.overrideWithValue(true),
          nowPlayingProvider.overrideWith((ref) => now.stream),
        ],
      );
      addTearDown(now.close);
      addTearDown(c.dispose);
      final sub = c.listen(chatLoadedSongProvider, (_, _) {});
      for (final id in [1, 2]) {
        now.add(NowPlaying(entryId: id, trackId: TrackId(id)));
        await pumpEventQueue();
        expect(sub.read(), TrackId(id));
      }
    });

    testWidgets('goes with another pick', (t) async {
      final s = await refused(t);
      await _choose(s, _clean);
      expect(notice, findsNothing);
      // And does not come back with the skill.
      await _choose(s, _run);
      expect(notice, findsNothing);
    });

    testWidgets('goes when the skill is deleted', (t) async {
      final s = await refused(t);
      s.container.read(fakeSkillsProvider.notifier).set([_clean]);
      await t.pump();
      await t.pump();
      await t.pump();
      expect(notice, findsNothing);
    });

    testWidgets('goes when the text changes', (t) async {
      await refused(t);
      await _type(t, 'hỏi lại');
      expect(notice, findsNothing);
    });

    testWidgets('does not show for a skill taken off while sending', (t) async {
      final s = await _pump(t);
      await _choose(s, _run);
      final gate = s.session.sendGate = Completer<void>();
      s.session.sendResult = missingLyrics(_run);
      await _type(t, 'hỏi');
      await pressEnter(t);
      await _choose(s, _clean);
      gate.complete();
      await t.pump();
      await t.pump();
      expect(notice, findsNothing);
    });

    testWidgets('does not show in another chat', (t) async {
      final s = await _pump(t);
      await s.session.open(2);
      s.container
          .read(composerSkillOverridesProvider.notifier)
          .choose(2, SkillChoice.skill(_run.id));
      await t.pump();
      s.container
          .read(composerSendNoticeProvider.notifier)
          .set(NoticeSkillTooLarge(owner(_run)));
      expect(s.container.read(composerSendNoticeProvider), isNull);
    });

    testWidgets('a long queue of the skill offers the short version', (
      t,
    ) async {
      final s = await refused(
        t,
        result: SendOversize(
          const [AiVariable.queue],
          skillName: _run.name,
          skill: owner(_run),
        ),
      );
      expect(
        find.textContaining('{{queue}} of skill ${_run.name}'),
        findsOneWidget,
      );
      expect(find.text(l10n.aiChatActionCancel), findsNothing);
      s.session.sendResult = null;
      await t.tap(find.textContaining('Send the short version'));
      await t.pump();
      expect(s.sends.last, 'send short hỏi');
    });

    testWidgets('a skill too large for the model offers only [Bỏ skill]', (
      t,
    ) async {
      await refused(t, result: SendSkillTooLarge(owner(_run)));
      expect(
        find.textContaining('Skill ${_run.name} with this message is over'),
        findsOneWidget,
      );
      expect(find.text('Remove skill'), findsOneWidget);
      expect(chip(t).state, KContextChipState.struck);
    });

    testWidgets('goes when the loaded song changes', (t) async {
      final song = NotifierProvider<_Song, int>(_Song.new);
      final s = await pumpComposer(
        t,
        overrides: [
          chatLoadedSongProvider.overrideWith((ref) => ref.watch(song)),
        ],
      );
      s.container.read(fakeSkillsProvider.notifier).set(_all);
      await _choose(s, _run);
      s.session.sendResult = missingLyrics(_run);
      await _type(t, 'hỏi');
      await pressEnter(t);
      await t.pump();
      expect(notice, findsOneWidget);
      s.container.read(song.notifier).next();
      await t.pump();
      await t.pump();
      expect(notice, findsNothing);
    });

    for (final (what, change) in [
      ('the song changes', (ProviderContainer c) {}),
      (
        'a tool group is switched on',
        (ProviderContainer c) => c
            .read(fakeComposerSettingsProvider.notifier)
            .set(ComposerSettings()),
      ),
    ]) {
      testWidgets('goes quietly when $what behind another page', (t) async {
        final song = NotifierProvider<_Song, int>(_Song.new);
        final s = await pumpComposer(
          t,
          overrides: [
            chatLoadedSongProvider.overrideWith((ref) => ref.watch(song)),
          ],
        );
        s.container.read(fakeSkillsProvider.notifier).set(_all);
        final settings = s.container.read(
          fakeComposerSettingsProvider.notifier,
        );
        settings.set(ComposerSettings(enabledGroups: {}));
        await _choose(s, _run);
        s.session.sendResult = missingLyrics(_run);
        await _type(t, 'hỏi');
        await pressEnter(t);
        await t.pump();
        expect(notice, findsOneWidget);

        unawaited(
          Navigator.of(t.element(find.byType(TextField)))
              .push(MaterialPageRoute<void>(builder: (_) => const Scaffold())),
        );
        await t.pumpAndSettle();
        if (what == 'the song changes') {
          s.container.read(song.notifier).next();
        } else {
          change(s.container);
        }
        await t.pump();
        Navigator.of(t.element(find.byType(Scaffold).last)).pop();
        await t.pumpAndSettle();

        expect(t.takeException(), isNull);
        expect(notice, findsNothing);
        expect(s.container.read(composerSendNoticeProvider), isNull);
      });
    }

    for (final (what, result) in [
      ('a skill too large', SendSkillTooLarge(owner(_run))),
      (
        'a long value of the skill',
        SendOversize(
          const [AiVariable.queue],
          skillName: _run.name,
          skill: owner(_run),
        ),
      ),
      ('a long value of the field', const SendOversize([AiVariable.queue])),
    ]) {
      for (final (other, install, model) in [
        ('model', 'p1', 'm2'),
        ('plugin', 'p2', 'm1'),
      ]) {
        testWidgets('$what: the note goes with another $other', (t) async {
          final s = await refused(t, result: result);
          expect(s.container.read(composerSendNoticeProvider), isNotNull);
          s.container
              .read(fakeChatBindingProvider.notifier)
              .set(installId: install, model: model);
          await t.pump();
          await t.pump();
          expect(s.container.read(composerSendNoticeProvider), isNull);
        });
      }

      for (final byChip in [false, true]) {
        // A value too long is too long for the other model as well.
        final leaves = result is SendOversize;
        testWidgets('$what: a refusal after a switch of the model leaves '
            '${leaves ? 'its' : 'no'} note'
            '${byChip ? ' (prompt chip)' : ''}', (t) async {
          final s = await pumpComposer(t, promptChips: true);
          s.container.read(fakeSkillsProvider.notifier).set(_all);
          await _choose(s, _run);
          final gate = s.session.sendGate = Completer<void>();
          s.session.sendResult = result;
          if (byChip) {
            await t.tap(find.byType(KChip).first);
          } else {
            await _type(t, 'hỏi');
            await pressEnter(t);
          }
          await t.pump();
          expect(s.sends, hasLength(1));
          s.container
              .read(fakeChatBindingProvider.notifier)
              .set(installId: 'p1', model: 'm2');
          await t.pump();
          await t.pump();
          gate.complete();
          await t.pump();
          await t.pump();
          expect(
            s.container.read(composerSendNoticeProvider),
            leaves ? isNotNull : isNull,
          );
        });
      }
    }

    testWidgets('a refused prompt chip leaves the same note', (t) async {
      final s = await pumpComposer(t, promptChips: true);
      s.container.read(fakeSkillsProvider.notifier).set(_all);
      await _choose(s, _run);
      s.session.sendResult = missingLyrics(_run);
      await t.tap(find.byType(KChip).first);
      await t.pump();
      await t.pump();
      expect(s.sends, hasLength(1));
      expect(notice, findsOneWidget);
    });

    testWidgets('goes when a tool group is switched on', (t) async {
      final s = await refused(t);
      final settings = s.container.read(fakeComposerSettingsProvider.notifier);
      settings.set(ComposerSettings(enabledGroups: {}));
      await t.pump();
      expect(notice, findsOneWidget);
      settings.set(ComposerSettings());
      await t.pump();
      await t.pump();
      expect(notice, findsNothing);
    });
  });
}
