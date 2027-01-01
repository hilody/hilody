import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/domain/output/chat_readiness.dart';
import 'package:hilody/src/ai/domain/settings/prompt_template.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/domain/skills/store_skill.dart';
import 'package:hilody/src/ai/domain/variables/fill_issue.dart';
import 'package:hilody/src/ai/domain/variables/variable_catalog.dart';
import 'package:hilody/src/ai/state/chat_attachments.dart';
import 'package:hilody/src/ai/state/chat_send.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/ai/state/chat_view/composer_inputs.dart';
import 'package:hilody/src/ai/state/chat_view/composer_skill.dart';
import 'package:hilody/src/ai/state/chat_view/composer_view.dart';
import 'package:hilody/src/ai/ui/ai_settings_link.dart';
import 'package:hilody/src/ai/ui/composer/chat_notice_card.dart';
import 'package:hilody/src/ai/ui/composer/composer.dart';
import 'package:hilody/src/ai/ui/composer/composer_text_controller.dart';
import 'package:hilody/src/ai/ui/composer/mention_list.dart';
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

/// What the field shows while [skill] is chosen and [words] are written.
String _led(AiSkill skill, [String words = '']) => '/${skill.name} $words';

/// Types [words] behind the skill's name (typing [words] alone would take the
/// skill off with the rest of the text).
Future<void> _say(WidgetTester tester, String words, [AiSkill? skill]) =>
    _type(tester, _led(skill ?? _run, words));

/// The caret at the end of [text] in the field, as an edit leaves it.
TextEditingValue _caretAtEnd(String text) => TextEditingValue(
  text: text,
  selection: TextSelection.collapsed(offset: text.length),
);

SkillPart _latest(AiSkill skill) => SkillPart(
  source: SkillSource.user,
  id: skill.id,
  name: skill.name,
  tools: null,
  content: const [],
);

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

  test('the longest name leads, unless the chosen one does too', () {
    final sum = _skill('10', 'Tóm tắt');
    final long = _skill('11', 'Tóm tắt lời');
    final twin = _skill('12', 'Tóm tắt');
    final all = [sum, long, twin];
    AiSkill? at(String text, {AiSkill? prefer, List<AiSkill>? of}) =>
        skillAtStart(text, of ?? all, broken: {_broken.id}, prefer: prefer);
    const text = '/Tóm tắt lời bài này';
    expect(at(text), long);
    expect(at(text, prefer: sum), sum);
    expect(at('/Tóm tắt x', prefer: twin), twin);
    expect(at('/Tóm tắt', prefer: long), sum);
    expect(at('/Tom tat'), isNull);
    expect(at('/Tóm tắtx'), isNull);
    expect(at('/${_hidden.name}', of: _all), isNull);
    expect(at('/${_broken.name}', of: _all), isNull);
  });

  testWidgets('typing "/" lists the skills; a tap writes the name', (t) async {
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
    expect(s.controller.value.text, _led(_run));
    expect(s.controller.selection.baseOffset, _led(_run).length);
    expect(_choice(s), SkillChoice.skill(_run.id));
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
    expect(s.controller.text, _led(_run, 'mưa chiều'));
    expect(s.controller.selection.baseOffset, _led(_run).length);
    expect(_choice(s), SkillChoice.skill(_run.id));
  });

  testWidgets('"/" wins over the variable list', (t) async {
    await _pump(t);
    await _type(t, '/{{ti');
    expect(find.byType(KSuggestionList<AiSkill>), findsOneWidget);
    expect(find.byType(KSuggestionList<AiVariable>), findsNothing);
    // No "/word" at the caret any more: the "/" list is closed.
    await _type(t, '/ x {{ti');
    expect(find.byType(KSuggestionList<AiSkill>), findsNothing);
    expect(find.byType(KSuggestionList<AiVariable>), findsOneWidget);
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
    expect(s.controller.text, _led(_clean));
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
    // Something is left to send once "/nhac" has become the skill.
    await _type(t, '/nhac @nowplaying');
    s.controller.selection = const TextSelection.collapsed(offset: 5);
    await _settle(t);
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

  testWidgets('a running turn closes the list; deleting the name still takes '
      'the skill off', (t) async {
    final s = await _pump(t);
    await _choose(s, _run);
    s.session.setTurn(TurnState.streaming);
    await _settle(t);
    await _type(t, '/nhac');

    expect(find.byType(KSuggestionList<AiSkill>), findsNothing);
    expect(_choice(s), SkillChoice.none);
  });

  testWidgets('the hint names "/" on one line', (t) async {
    await _pump(t, size: _phone);
    final field = t.widget<TextField>(find.byType(TextField));
    expect(field.decoration!.hintText, contains('/ skill'));
    expect(field.decoration!.hintMaxLines, 1);
  });

  testWidgets('a skill switched off takes its name along, and brings it '
      'back', (t) async {
    final s = await _pump(t);
    await _choose(s, _run);
    await _say(t, 'abc');

    final off = _skill(_run.id, _run.name, showInSlash: false);
    s.container.read(fakeSkillsProvider.notifier).set([off]);
    await _settle(t);
    expect(s.controller.text, 'abc');

    s.container.read(fakeSkillsProvider.notifier).set([_run]);
    await _settle(t);
    expect(s.controller.text, _led(_run, 'abc'));
  });

  testWidgets('a renamed skill renames the words in the field', (t) async {
    final s = await _pump(t);
    await _choose(s, _run);
    await _say(t, 'abc');
    final renamed = _skill(_run.id, 'Chạy');
    s.container.read(fakeSkillsProvider.notifier).set([renamed]);
    await _settle(t);
    expect(s.controller.text, '/Chạy abc');
    expect(_choice(s), SkillChoice.skill(_run.id));
  });

  testWidgets('another chat never keeps the skill of the one before', (
    t,
  ) async {
    final held = Completer<SkillPart?>();
    final s = await pumpComposer(
      t,
      overrides: [
        fakeLatestSkillProvider.overrideWithValue(
          (id, _) => id == 1 ? Future.value(_latest(_run)) : held.future,
        ),
      ],
    );
    s.container.read(fakeSkillsProvider.notifier).set(_all);
    await _settle(t);
    expect(s.controller.text, _led(_run));

    await s.session.open(2);
    await _settle(t);
    // Still being read: the text waits, and nothing is chosen from it.
    await _say(t, 'abc');
    expect(s.container.read(composerSkillOverridesProvider)[2], isNull);
    held.complete(null);
    await _settle(t);
    expect(s.controller.text, 'abc');
    expect(s.container.read(composerSkillOverridesProvider), isEmpty);
  });

  testWidgets('a key right after another chat opened leaves its skill alone', (
    t,
  ) async {
    final s = await _pump(t);
    await _choose(s, _run);
    s.container
        .read(composerSkillOverridesProvider.notifier)
        .choose(2, SkillChoice.skill(_clean.id));
    // Not awaited: nothing may run between the switch and the key.
    unawaited(s.session.open(2));
    // No frame yet: the field still starts with the skill of the chat before.
    s.controller.value = _caretAtEnd(_led(_run, 'x'));
    expect(
      s.container.read(composerSkillOverridesProvider)[2],
      SkillChoice.skill(_clean.id),
    );
    await _settle(t);
    expect(s.controller.text, _led(_clean, 'x'));
  });

  testWidgets('words typed while the skill is read end up behind it', (
    t,
  ) async {
    final held = Completer<SkillPart?>();
    final s = await pumpComposer(
      t,
      overrides: [
        fakeLatestSkillProvider.overrideWithValue((_, _) => held.future),
      ],
    );
    s.container.read(fakeSkillsProvider.notifier).set(_all);
    await _type(t, 'a');
    expect(s.controller.text, 'a');
    held.complete(_latest(_run));
    await _settle(t);
    expect(s.controller.value, _caretAtEnd(_led(_run, 'a')));
  });

  testWidgets('a chat whose skill cannot be read keeps the text', (t) async {
    final s = await pumpComposer(
      t,
      overrides: [
        fakeLatestSkillProvider.overrideWithValue(
          (_, _) => Future.error(StateError('store failed')),
        ),
      ],
    );
    await _type(t, '/gì đó');
    await _settle(t);
    expect(s.controller.text, '/gì đó');
    expect(s.container.read(composerSkillOverridesProvider), isEmpty);
  });

  testWidgets('a send refused as the skill could not be read keeps its note '
      'when the name shows up', (t) async {
    var fails = true;
    final s = await pumpComposer(
      t,
      overrides: [
        fakeLatestSkillProvider.overrideWithValue(
          (_, _) => fails
              ? Future.error(StateError('store failed'))
              : Future.value(_latest(_run)),
        ),
      ],
    );
    s.container.read(fakeSkillsProvider.notifier).set(_all);
    await _type(t, 'abc');
    s.session.sendResult = const SendFailed();
    await t.tap(find.byTooltip('Send'));
    await _settle(t);
    fails = false;
    s.container.invalidate(latestUserSkillProvider((1, null)));
    await _settle(t);

    expect(s.controller.text, _led(_run, 'abc'));
    expect(s.container.read(composerSendNoticeProvider), isNotNull);
    await _type(t, _led(_run, 'abcd'));
    expect(s.container.read(composerSendNoticeProvider), isNull);
  });

  testWidgets('no chat open: the name is only words', (t) async {
    final s = await pumpComposer(t);
    s.container.read(fakeSkillsProvider.notifier).set(_all);
    s.session.shutChat();
    await t.pump();
    await _say(t, 'x');
    expect(s.controller.text, _led(_run, 'x'));
    expect(s.container.read(composerSkillOverridesProvider), isEmpty);
  });

  group('the name in the field is the skill', () {
    testWidgets('a delete at its end takes all of it, and the skill', (
      t,
    ) async {
      final s = await _pump(t);
      await _choose(s, _run);
      await _say(t, '');
      // One for the space, one for the name.
      for (final want in ['/${_run.name}', '']) {
        final text = s.controller.text;
        t.testTextInput.updateEditingValue(
          _caretAtEnd(text.substring(0, text.length - 1)),
        );
        await _settle(t);
        expect(s.controller.text, want);
      }
      expect(_choice(s), SkillChoice.none);
    });

    for (final (what, steps) in [
      ('put back by undo or a paste', ['', '/Nhạc chạy bộ abc']),
      ('pasted into an empty field', ['/Nhạc chạy bộ abc']),
    ]) {
      testWidgets('$what, it chooses the skill and is not doubled', (t) async {
        final s = await _pump(t);
        for (final text in steps) {
          await _type(t, text);
        }
        expect(s.controller.text, _led(_run, 'abc'));
        expect(_choice(s), SkillChoice.skill(_run.id));
      });
    }

    testWidgets('typed key by key it chooses the skill; the box then counts as '
        'empty', (t) async {
      final s = await _pump(t, size: _phone);
      await focusComposer(t);
      for (var i = 1; i <= _run.name.length + 1; i++) {
        await _type(t, '/${_run.name}'.substring(0, i));
      }
      expect(s.controller.text, '/${_run.name}');
      expect(_choice(s), SkillChoice.skill(_run.id));
      expect(find.byType(KSuggestionList<AiSkill>), findsNothing);
      expect(
        t.widget<IconButton>(byAnyIconButton(l10n.aiChatSend)).onPressed,
        isNull,
      );
      FocusManager.instance.primaryFocus!.unfocus();
      await t.pumpAndSettle();
      expect(optionsButton, findsNothing);
    });

    testWidgets('a "/" in front of it takes the skill off until it goes', (
      t,
    ) async {
      final s = await _pump(t);
      await _choose(s, _run);
      await _say(t, 'abc');
      await _type(t, '/${_led(_run, 'abc')}');
      expect(_choice(s), SkillChoice.none);
      expect(s.controller.text, '/${_led(_run, 'abc')}');
      await _type(t, _led(_run, 'abc'));
      expect(_choice(s), SkillChoice.skill(_run.id));
    });

    testWidgets('another skill chosen in front of it replaces it', (t) async {
      final s = await _pump(t);
      await _choose(s, _run);
      await _say(t, 'abc');
      t.testTextInput.updateEditingValue(
        TextEditingValue(
          text: '/${_led(_run, 'abc')}',
          selection: const TextSelection.collapsed(offset: 1),
        ),
      );
      await _settle(t);
      await t.tap(_row(_clean.name));
      await _settle(t);
      expect(s.controller.text, _led(_clean, 'abc'));
      expect(_choice(s), SkillChoice.skill(_clean.id));
      await pressEnter(t);
      expect(s.sends, ['send abc']);
    });

    testWidgets('a "/" in front of a name that begins a longer one costs no '
        'word', (t) async {
      final sum = _skill('10', 'Tóm tắt');
      final long = _skill('11', 'Tóm tắt lời');
      final s = await _pump(t, skills: [sum, long, _clean]);
      await _choose(s, sum);
      await _say(t, 'lời bài này', sum);
      final typed = TextEditingValue(
        text: '/${_led(sum, 'lời bài này')}',
        selection: const TextSelection.collapsed(offset: 1),
      );
      t.testTextInput.updateEditingValue(typed);
      await _settle(t);
      await _type(t, _led(sum, 'lời bài này'));
      expect(_choice(s), SkillChoice.skill(sum.id));

      t.testTextInput.updateEditingValue(typed);
      await _settle(t);
      await t.tap(_row(_clean.name));
      await _settle(t);
      expect(s.controller.text, _led(_clean, 'lời bài này'));
    });

    testWidgets('the chosen one of two skills of a name stays chosen', (
      t,
    ) async {
      final twin = _skill('6', _run.name);
      final s = await _pump(t, skills: [_run, twin]);
      await _choose(s, twin);
      await _say(t, 'abc');
      expect(_choice(s), SkillChoice.skill(twin.id));
    });

    testWidgets('a longer name the words begin does not take over', (t) async {
      final sum = _skill('10', 'Tóm tắt');
      final long = _skill('11', 'Tóm tắt lời');
      final s = await _pump(t, skills: [sum, long]);
      await _choose(s, sum);
      await _type(t, '/Tóm tắt lời bài này');
      expect(_choice(s), SkillChoice.skill(sum.id));
    });

    testWidgets('emptying the field takes the skill off', (t) async {
      final s = await _pump(t);
      await _choose(s, _run);
      await _say(t, 'abc');
      await _type(t, '');
      expect(_choice(s), SkillChoice.none);
      expect(s.controller.text, isEmpty);
    });

    testWidgets('the "{{" and "@" lists open behind it', (t) async {
      final s = await _pump(t);
      s.container.read(chatAttachmentsProvider.notifier).setSuggestions(const [
        ChipPart(kind: ChipKind.nowPlaying),
      ]);
      await _choose(s, _run);
      await _say(t, '{{ti');
      expect(find.byType(KSuggestionList<AiVariable>), findsOneWidget);
      await _say(t, '@');
      expect(find.byType(MentionList), findsOneWidget);
    });

    testWidgets('desktop: Enter right behind it opens no list and sends '
        'nothing', (t) async {
      final s = await _pump(t, skills: [_skill('7', 'DJ')]);
      await _type(t, '/DJ');
      expect(_choice(s), const SkillChoice.skill('7'));
      expect(find.byType(KSuggestionList<AiSkill>), findsNothing);
      await pressEnter(t);
      expect(s.sends, isEmpty);
      expect(s.controller.text, '/DJ');
    });
  });

  group('after a send', () {
    testWidgets('the name stays, the phone folds and Send is off', (t) async {
      final s = await _pump(t, size: _phone);
      await focusComposer(t);
      await _choose(s, _run);
      await _say(t, 'abc');
      await t.tap(byAnyIconButton(l10n.aiChatSend));
      await t.pumpAndSettle();
      expect(s.sends, ['send abc']);
      expect(s.controller.text, _led(_run));
      expect(optionsButton, findsNothing);
      expect(
        t.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
        isFalse,
      );
      expect(
        t.widget<IconButton>(byAnyIconButton(l10n.aiChatSend)).onPressed,
        isNull,
      );
    });

    /// The composer gone from the screen, the providers kept.
    Future<void> leave(ComposerSetup s) => s.tester.pumpWidget(
      UncontrolledProviderScope(
        container: s.container,
        child: const MaterialApp(home: SizedBox()),
      ),
    );

    /// Back on screen.
    Future<void> comeBack(ComposerSetup s) async {
      await s.tester.pumpWidget(
        UncontrolledProviderScope(
          container: s.container,
          child: MaterialApp(
            theme: buildHilodyTheme(brightness: Brightness.light),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: Composer()),
          ),
        ),
      );
      await _settle(s.tester);
    }

    testWidgets('a send that ends after the chat left keeps the name', (
      t,
    ) async {
      final s = await _pump(t);
      await _choose(s, _run);
      await _say(t, 'abc');
      s.session.sendGate = Completer<void>();
      await pressEnter(t);
      await leave(s);
      s.session.sendGate!.complete();
      await t.pump();
      await comeBack(s);
      expect(s.controller.text, _led(_run));
    });

    testWidgets('a skill deleted while the chat is away takes its name', (
      t,
    ) async {
      final s = await _pump(t);
      await _choose(s, _run);
      await _say(t, 'abc');
      await leave(s);
      s.container.read(fakeSkillsProvider.notifier).set([_clean]);
      await t.pump();
      await comeBack(s);
      expect(s.controller.text, 'abc');
    });
  });

  group('a saved prompt', () {
    Future<ComposerSetup> prompted(WidgetTester t) async {
      final s = await pumpComposer(t, promptChips: true);
      s.container.read(fakeSkillsProvider.notifier).set(_all);
      s.container
          .read(fakeComposerSettingsProvider.notifier)
          .set(
            ComposerSettings(
              prompts: const [PromptTemplate(label: 'Say hi', body: 'Say hi')],
            ),
          );
      await _choose(s, _run);
      return s;
    }

    testWidgets('over the name alone is sent at once, with the skill', (
      t,
    ) async {
      final s = await prompted(t);
      await t.tap(find.text('Say hi'));
      await _settle(t);
      expect(s.sends, ['send Say hi']);
      expect(s.controller.text, _led(_run));
    });

    testWidgets('goes between the name and the words', (t) async {
      final s = await prompted(t);
      await _say(t, 'abc');
      await t.tap(find.text('Say hi'));
      await _settle(t);
      expect(s.sends, isEmpty);
      expect(s.controller.text, _led(_run, 'Say hi\nabc'));
      expect(_choice(s), SkillChoice.skill(_run.id));
    });

    testWidgets('that is refused stays behind the name', (t) async {
      final s = await prompted(t);
      s.session.sendResult = const SendFailed();
      await t.tap(find.text('Say hi'));
      await _settle(t);
      expect(s.controller.text, _led(_run, 'Say hi'));
    });
  });

  testWidgets('the name is painted as a token, and as a warning while a note '
      'is about the skill', (t) async {
    final s = await _pump(t);
    await _choose(s, _run);
    TextSpan head() => s.controller
        .buildTextSpan(
          context: t.element(find.byType(EditableText)),
          withComposing: false,
        )
        .children!
        .cast<TextSpan>()
        .first;
    final scheme = Theme.of(t.element(find.byType(EditableText))).colorScheme;
    expect(head().text, '/${_run.name}');
    expect(head().style?.color, scheme.primary);

    s.container
        .read(composerSendNoticeProvider.notifier)
        .set(
          NoticeSkillTooLarge(
            SkillOwner(conversationId: 1, skillId: _run.id, name: _run.name),
          ),
        );
    await _settle(t);
    expect(head().style?.backgroundColor, scheme.tertiaryContainer);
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

    final notice = find.text('The playing song has no lyrics');

    Future<ComposerSetup> refused(WidgetTester t, {SendResult? result}) async {
      final s = await _pump(t);
      await _choose(s, _run);
      s.session.sendResult = result ?? missingLyrics(_run);
      await _say(t, 'hỏi');
      await pressEnter(t);
      await t.pump();
      return s;
    }

    Set<String> warned(ComposerSetup s) =>
        (s.controller as ComposerTextController).warned;

    testWidgets('the field words, a warned name, and Send may try again', (
      t,
    ) async {
      final s = await refused(t);
      expect(notice, findsOneWidget);
      expect(find.text('Find lyrics'), findsOneWidget);
      expect(byAnyIconButton(l10n.aiChatNoticeDismiss), findsOneWidget);
      expect(warned(s), {'/${_run.name}'});
      expect(s.container.read(composerViewProvider).canSend, isTrue);

      // The skill goes with its name; the card with it.
      await _type(t, 'hỏi');
      expect(_choice(s), SkillChoice.none);
      expect(notice, findsNothing);
      expect(s.controller.text, 'hỏi');
    });

    for (final (variable, reason, words) in [
      (AiVariable.lyrics, nothingPlaying, 'Nothing is playing'),
      (AiVariable.album, 'the song has no album', 'has no {{album}}'),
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
        expect(find.text('Find lyrics'), findsNothing);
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
            nothingPlaying => l10n.aiChatNoticeMissingPlaying,
            playingSongUnavailable => l10n.aiChatNoticeMissingUnavailable,
            _ => l10n.aiChatNoticeMissingValue('{{album}}'),
          }),
          findsOneWidget,
        );
        expect(find.text('Find lyrics'), findsNothing);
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

    testWidgets('its button finds the lyrics', (t) async {
      var asked = 0;
      final s = await pumpComposer(
        t,
        overrides: [chatFindLyricsProvider.overrideWithValue((_) => asked++)],
      );
      s.container.read(fakeSkillsProvider.notifier).set(_all);
      await _choose(s, _run);
      s.session.sendResult = missingLyrics(_run);
      await _say(t, 'hỏi');
      await pressEnter(t);
      await t.pump();
      await t.tap(find.text('Find lyrics'));
      expect(asked, 1);
    });

    testWidgets('its button opens the AI tools', (t) async {
      final s = await refused(
        t,
        result: SendMissingData([
          VariableIssue(
            const FillGroupOff(AiVariable.queue),
            skillName: _run.name,
          ),
        ], skill: owner(_run)),
      );
      await t.tap(find.text(l10n.aiChatActionOpenSettings));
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
      expect(find.text(l10n.aiChatNoticeMissingQueue), findsOneWidget);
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
      await _say(t, 'hỏi lại');
      expect(notice, findsNothing);
    });

    testWidgets('does not show for a skill taken off while sending', (t) async {
      final s = await _pump(t);
      await _choose(s, _run);
      final gate = s.session.sendGate = Completer<void>();
      s.session.sendResult = missingLyrics(_run);
      await _say(t, 'hỏi');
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
      expect(find.text(l10n.aiChatNoticeOversizeQueue), findsOneWidget);
      expect(warned(s), {'/${_run.name}'});
      s.session.sendResult = null;
      await t.tap(find.text('Send 50 songs'));
      await t.pump();
      expect(s.sends.last, 'send short hỏi');
    });

    testWidgets('a skill too large for the model offers only the ×', (t) async {
      final s = await refused(t, result: SendSkillTooLarge(owner(_run)));
      expect(find.text(l10n.aiChatNoticeSkillTooLarge), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
      expect(byAnyIconButton(l10n.aiChatNoticeDismiss), findsOneWidget);
      expect(warned(s), {'/${_run.name}'});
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
      await _say(t, 'hỏi');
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
        await _say(t, 'hỏi');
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
            await _say(t, 'hỏi');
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
