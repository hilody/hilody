import 'dart:async';

import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/domain/output/chat_readiness.dart';
import 'package:hilody/src/ai/domain/settings/prompt_template.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/domain/variables/template_analysis.dart';
import 'package:hilody/src/ai/domain/variables/variable_catalog.dart';
import 'package:hilody/src/ai/domain/variables/variable_filler.dart';
import 'package:hilody/src/ai/state/chat_attachments.dart';
import 'package:hilody/src/ai/state/chat_send.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/ai/state/chat_view/composer_draft.dart';
import 'package:hilody/src/ai/state/chat_view/composer_inputs.dart';
import 'package:hilody/src/ai/state/chat_view/composer_view.dart';
import 'package:hilody/src/ai/ui/composer/chat_notice_card.dart';
import 'package:hilody/src/ai/ui/composer/composer.dart';
import 'package:hilody/src/ai/ui/composer/composer_text_controller.dart';
import 'package:hilody/src/ai/ui/composer/context_chips.dart';
import 'package:hilody/src/ai/ui/composer/prompt_chips.dart';
import 'package:hilody/src/foundation/app_logger.dart';
import 'package:hilody_ui/hilody_ui.dart' show KChip, KRadius;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/icon_button_finders.dart';
import '../../../support/hilody_ui_finders.dart' show byEnabledState;
import '../support/chat_list_harness.dart';
import '../support/chat_ui_support.dart';
import 'composer_harness.dart';

const _phone = Size(400, 800);

void main() {
  group('send', () {
    testWidgets('send disabled per readiness', (tester) async {
      final handle = tester.ensureSemantics();
      final setup = await pumpComposer(tester, readiness: const ChatNeedsKey());
      expect(byEnabledState('Send', enabled: false), findsOneWidget);

      setup.container
          .read(fakeChatReadinessProvider.notifier)
          .set(const ChatReady());
      await tester.pump();
      expect(byEnabledState('Send', enabled: true), findsOneWidget);
      handle.dispose();
    });

    testWidgets('the focused field draws no ring inside the composer', (
      tester,
    ) async {
      await pumpComposer(tester);
      await typeInComposer(tester, 'hello');
      await tester.pumpAndSettle();
      final primary = Theme.of(tester.element(find.byType(TextField)))
          .colorScheme
          .primary;
      expect(
        find.byType(InputDecorator),
        isNot(
          paints..rrect(
            color: primary,
            strokeWidth: 2,
            style: PaintingStyle.stroke,
          ),
        ),
      );
    });

    testWidgets('a sent message empties the field', (tester) async {
      final setup = await pumpComposer(tester);
      await typeInComposer(tester, 'hello');
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();
      expect(setup.sends, ['send hello']);
      expect(setup.controller.text, isEmpty);
    });

    testWidgets('Stop replaces Send while the model streams', (tester) async {
      final setup = await pumpComposer(tester);
      setup.session.setTurn(TurnState.streaming);
      await tester.pump();
      expect(find.byTooltip('Send'), findsNothing);
      await tester.tap(find.byTooltip('Stop'));
      await tester.pump();
      expect(setup.session.calls, contains('stop'));
    });

    testWidgets('the options button says service, model and permission', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpComposer(tester);
      expect(
        find.semantics.byLabel(
          'Options for this chat: Claude · m1 · Permission: Ask first',
        ),
        findsOneWidget,
      );
      expect(find.text('Ask first'), findsNothing);
      handle.dispose();
    });
  });

  group('Enter', () {
    testWidgets('Enter sends on desktop, Shift+Enter is a new line', (
      tester,
    ) async {
      final desktop = await pumpComposer(tester);
      await typeInComposer(tester, 'hello');
      await pressEnter(tester, shift: true);
      expect(desktop.sends, isEmpty, reason: 'Shift+Enter is a new line');
      await pressEnter(tester);
      expect(desktop.sends, ['send hello']);
    });

    testWidgets('Enter is a new line on the phone', (tester) async {
      final phone = await pumpComposer(tester, size: _phone);
      await typeInComposer(tester, 'hello');
      await pressEnter(tester);
      expect(phone.sends, isEmpty);
      expect(
        tester.widget<TextField>(find.byType(TextField)).textInputAction,
        TextInputAction.newline,
      );
    });

    testWidgets('Enter sends in a narrow window on Linux', (tester) async {
      final setup = await pumpComposer(tester, size: _phone);
      await typeInComposer(tester, 'hello');
      await pressEnter(tester);
      expect(setup.sends, ['send hello']);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('Enter while composing does not send', (tester) async {
      final setup = await pumpComposer(tester);
      await typeInComposer(tester, '');
      setup.controller.value = const TextEditingValue(
        text: 'xin',
        selection: TextSelection.collapsed(offset: 3),
        composing: TextRange(start: 0, end: 3),
      );
      await tester.pump();
      await pressEnter(tester);
      expect(setup.sends, isEmpty);

      // The input method commits: Enter sends again.
      setup.controller.value = setup.controller.value.copyWith(
        composing: TextRange.empty,
      );
      await tester.pump();
      await pressEnter(tester);
      expect(setup.sends, ['send xin']);
    });
  });

  group('variables', () {
    test('composing text keeps its underline inside a highlighted var', () {
      const text = 'see {{title}} now';
      final span = buildComposerSpan(
        text: text,
        composing: const TextRange(start: 6, end: 11),
        style: null,
        spans: analyzeTemplate(text, (_) => true).spans,
        styleOf: (_) => const TextStyle(color: Color(0xFF00AA00)),
      );
      final pieces = span.children!.cast<TextSpan>();
      expect(pieces.map((p) => p.text), ['see ', '{{', 'title', '}}', ' now']);
      TextSpan piece(String t) => pieces.firstWhere((p) => p.text == t);
      // Inside the variable and composing: coloured and underlined.
      expect(piece('title').style!.color, const Color(0xFF00AA00));
      expect(piece('title').style!.decoration, TextDecoration.underline);
      // Variable outside the composing range: coloured only.
      expect(piece('{{').style!.color, const Color(0xFF00AA00));
      expect(piece('{{').style!.decoration, isNull);
      // Plain text: untouched.
      expect(piece('see ').style, isNull);
    });

    testWidgets('typing {{ opens the list and a row inserts the variable', (
      tester,
    ) async {
      final setup = await pumpComposer(tester);
      await typeInComposer(tester, '');
      setup.controller.value = const TextEditingValue(
        text: 'ask {{no',
        selection: TextSelection.collapsed(offset: 8),
      );
      await tester.pump();
      expect(find.text('{{now_playing}}'), findsOneWidget);
      // The list is filtered by what follows the braces.
      expect(find.text('{{title}}'), findsNothing);

      await tester.tap(find.text('{{now_playing}}'));
      // The list fades out.
      await tester.pumpAndSettle();
      expect(setup.controller.text, 'ask {{now_playing}}');
      expect(find.text('{{now_playing}}'), findsNothing);
    });

    testWidgets('{{ while composing does not open the list', (tester) async {
      final setup = await pumpComposer(tester);
      await typeInComposer(tester, '');
      setup.controller.value = const TextEditingValue(
        text: '{{',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 0, end: 2),
      );
      await tester.pump();
      expect(find.text('{{title}}'), findsNothing);

      setup.controller.value = setup.controller.value.copyWith(
        composing: TextRange.empty,
      );
      await tester.pump();
      expect(find.text('{{title}}'), findsOneWidget);
    });
  });

  group('prompt chips', () {
    ComposerSettings prompts() => ComposerSettings(
      prompts: const [
        PromptTemplate(label: 'Say hi', body: 'Say hi'),
        PromptTemplate(label: 'Mood', body: 'Mood: {{input}}'),
        PromptTemplate(label: 'Lyrics', body: 'Explain {{lyrics}}'),
      ],
    );

    testWidgets('chip tap rules: send, fill above typed text, blank selected', (
      tester,
    ) async {
      final setup = await pumpComposer(tester, promptChips: true);
      setup.container
          .read(fakeComposerSettingsProvider.notifier)
          .set(prompts());
      await tester.pump();

      // Small prompt chips are outlined, like the empty-chat prompt buttons.
      expect(
        tester.widget<KChip>(find.widgetWithText(KChip, 'Say hi')).outlined,
        isTrue,
      );

      // An empty field sends at once.
      await tester.tap(find.text('Say hi'));
      await tester.pump();
      expect(setup.sends, ['send Say hi']);

      // Typed text goes under the prompt, nothing more is sent.
      setup.container
          .read(composerDraftProvider.notifier)
          .set(const TextEditingValue(text: 'abc'));
      await tester.pump();
      await tester.tap(find.text('Say hi'));
      await tester.pump();
      expect(setup.controller.text, 'Say hi\nabc');
      expect(setup.sends, hasLength(1));

      // A prompt with a blank is only filled in, the blank selected.
      setup.container
          .read(composerDraftProvider.notifier)
          .set(TextEditingValue.empty);
      await tester.pump();
      await tester.tap(find.text('Mood'));
      await tester.pump();
      expect(setup.controller.text, 'Mood: {{input}}');
      expect(
        setup.controller.selection.textInside(setup.controller.text),
        '{{input}}',
      );
      expect(setup.sends, hasLength(1));
    });

    testWidgets('a prompt that is not sent stays in the field', (tester) async {
      final setup = await pumpComposer(tester, promptChips: true);
      setup.container
          .read(fakeComposerSettingsProvider.notifier)
          .set(prompts());
      setup.session.sendResult = const SendFailed();
      await tester.pump();
      await tester.tap(find.text('Say hi'));
      await tester.pump();
      expect(setup.controller.text, 'Say hi');
    });

    testWidgets('a refused prompt keeps its note and the text', (tester) async {
      var searched = 0;
      final setup = await pumpComposer(
        tester,
        promptChips: true,
        overrides: [
          chatFindLyricsProvider.overrideWithValue((_) => searched++),
        ],
      );
      setup.container
          .read(fakeComposerSettingsProvider.notifier)
          .set(prompts());
      setup.session.sendResult = const SendMissingData([
        VariableIssue(FillMissing(AiVariable.lyrics, 'no lyrics')),
      ]);
      await tester.pump();
      await tester.tap(find.text('Lyrics'));
      await tester.pump();
      // The prompt is in the field, and the note says why it was not sent.
      expect(setup.controller.text, 'Explain {{lyrics}}');
      expect(find.text('The playing song has no lyrics'), findsOneWidget);
      await tester.tap(find.text('Find lyrics'));
      expect(searched, 1);
    });

    testWidgets('chips lock while streaming and dim without data', (
      tester,
    ) async {
      final setup = await pumpComposer(tester, promptChips: true);
      setup.container
          .read(fakeComposerSettingsProvider.notifier)
          .set(prompts());
      setup.container
          .read(fakePromptDataProvider.notifier)
          .set(const ChatPromptData(hasPlaying: false));
      await tester.pump();
      // No playing song: the lyrics prompt does nothing.
      expect(
        tester.getSemantics(find.text('Lyrics')),
        isSemantics(isEnabled: false),
      );
      await tester.tap(find.text('Lyrics'), warnIfMissed: false);
      await tester.pump();
      expect(setup.sends, isEmpty);

      setup.session.setTurn(TurnState.streaming);
      await tester.pump();
      await tester.tap(find.text('Say hi'));
      await tester.pump();
      expect(setup.sends, isEmpty);
    });
  });

  group('notices', () {
    testWidgets('missing variable notice keeps the text', (tester) async {
      var searched = 0;
      final setup = await pumpComposer(
        tester,
        overrides: [
          chatFindLyricsProvider.overrideWithValue((_) => searched++),
        ],
      );
      setup.session.sendResult = const SendMissingData([
        VariableIssue(FillMissing(AiVariable.lyrics, 'no lyrics')),
      ]);
      await typeInComposer(tester, 'Explain {{lyrics}}');
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();

      expect(find.text('The playing song has no lyrics'), findsOneWidget);
      expect(setup.controller.text, 'Explain {{lyrics}}');

      await tester.tap(find.text('Find lyrics'));
      expect(searched, 1);

      await tester.tap(byIconButton('Dismiss'));
      await tester.pump();
      expect(find.text('The playing song has no lyrics'), findsNothing);
      expect(setup.controller.text, 'Explain {{lyrics}}');
    });

    testWidgets('a leftover blank is selected for typing', (tester) async {
      final setup = await pumpComposer(tester);
      setup.session.sendResult = const SendMissingData([
        VariableIssue(FillLeftoverInput()),
      ]);
      await typeInComposer(tester, 'Mood: {{input}}');
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();
      expect(find.text('Type something in {{input}}'), findsOneWidget);
      expect(
        setup.controller.selection.textInside(setup.controller.text),
        '{{input}}',
      );
    });

    testWidgets('a variable whose tool is off names the tool', (tester) async {
      final setup = await pumpComposer(tester);
      setup.session.sendResult = const SendMissingData([
        VariableIssue(FillGroupOff(AiVariable.nowPlaying)),
      ]);
      await typeInComposer(tester, 'Tell me about {{now_playing}}');
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();
      expect(find.text('“Now playing” is off'), findsOneWidget);
      await tester.tap(find.text('Settings'));
      expect(setup.host.calls, ['openSettings /settings/ai/tools']);
    });

    testWidgets('editing the text ends the note of a refused send', (
      tester,
    ) async {
      final setup = await pumpComposer(tester);
      setup.session.sendResult = const SendFailed();
      await typeInComposer(tester, 'one');
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();
      expect(find.text('The message was not saved'), findsOneWidget);
      await typeInComposer(tester, 'one two');
      expect(find.text('The message was not saved'), findsNothing);
    });

    testWidgets('a send that throws logs only the type in release', (
      tester,
    ) async {
      final before = Logger.root.level;
      Logger.root.level = Level.ALL;
      final records = <LogRecord>[];
      final sub = Logger.root.onRecord.listen(records.add);
      addTearDown(() async {
        Logger.root.level = before;
        await sub.cancel();
      });
      final setup = await pumpComposer(tester);
      setup.session.sendError = StateError('SECRET-chat-text');
      await typeInComposer(tester, 'one');
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();
      final warning = records.singleWhere(
        (r) => r.level == Level.WARNING && r.message.startsWith('send failed'),
      );
      final printed = formatLogLine(warning, release: true);
      expect(printed, contains('StateError'));
      expect(printed, isNot(contains('SECRET-chat-text')));
      expect(
        records.any(
          (r) =>
              r.level == Level.FINE && r.message.contains('SECRET-chat-text'),
        ),
        isTrue,
      );
      expect(find.text('The message was not saved'), findsOneWidget);
    });

    testWidgets('a long queue sends the short version', (tester) async {
      final setup = await pumpComposer(tester);
      setup.session.sendResult = const SendOversize([AiVariable.queue]);
      await typeInComposer(tester, 'Clean {{queue}}');
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();
      expect(find.text('The queue is too long to send'), findsOneWidget);

      setup.session.sendResult = null;
      await tester.tap(find.widgetWithText(FilledButton, 'Send 50 songs'));
      await tester.pump();
      expect(setup.sends, [
        'send Clean {{queue}}',
        'send short Clean {{queue}}',
      ]);
      expect(setup.controller.text, isEmpty);
    });

    testWidgets('another long value offers the short version', (tester) async {
      final setup = await pumpComposer(tester);
      setup.session.sendResult = const SendOversize([AiVariable.lyrics]);
      await typeInComposer(tester, 'Explain {{lyrics}}');
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();
      expect(find.text('The content is too long to send'), findsOneWidget);
      expect(find.text('Send shorter'), findsOneWidget);
    });

    testWidgets('× on the oversize card keeps the text', (tester) async {
      final setup = await pumpComposer(tester);
      setup.session.sendResult = const SendOversize([AiVariable.queue]);
      await typeInComposer(tester, 'Clean {{queue}}');
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();
      await tester.tap(byIconButton('Dismiss'));
      await tester.pump();
      expect(find.text('The queue is too long to send'), findsNothing);
      expect(setup.controller.text, 'Clean {{queue}}');
      expect(setup.sends, hasLength(1));
    });

    Future<ComposerSetup> refused(WidgetTester tester) async {
      final setup = await pumpComposer(tester, size: const Size(400, 800));
      setup.session.sendResult = const SendOversize([AiVariable.queue]);
      await typeInComposer(tester, 'Clean {{queue}}');
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      return setup;
    }

    final card = find.text('The queue is too long to send');

    testWidgets('a swipe past a quarter closes the card, keeps the text', (
      tester,
    ) async {
      final setup = await refused(tester);
      await tester.drag(card, const Offset(-150, 0));
      await tester.pumpAndSettle();
      expect(card, findsNothing);
      expect(setup.controller.text, 'Clean {{queue}}');
      expect(setup.sends, hasLength(1));
    });

    testWidgets('a fling closes the card', (tester) async {
      await refused(tester);
      await tester.fling(card, const Offset(60, 0), 1500);
      await tester.pumpAndSettle();
      expect(card, findsNothing);
    });

    testWidgets('the same refusal again during the slide shows its card', (
      tester,
    ) async {
      final setup = await refused(tester);
      final left = tester.getTopLeft(card).dx;
      await tester.drag(card, const Offset(-150, 0));
      await tester.pump(const Duration(milliseconds: 40));
      setup.container
          .read(composerSendNoticeProvider.notifier)
          // ignore: prefer_const_constructors, a const would be the same note.
          .set(NoticeOversize([AiVariable.queue]));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(card).dx, left);
    });

    testWidgets('a short swipe leaves the card', (tester) async {
      await refused(tester);
      await tester.timedDrag(
        card,
        const Offset(60, 0),
        const Duration(seconds: 1),
      );
      await tester.pumpAndSettle();
      expect(card, findsOneWidget);
    });

    testWidgets('a card without × does not move', (tester) async {
      await pumpComposer(
        tester,
        size: const Size(400, 800),
        readiness: const ChatNeedsKey(),
      );
      await tester.pumpAndSettle();
      final text = find.text('Claude needs an API key');
      final left = tester.getTopLeft(text).dx;
      final gesture = await tester.startGesture(tester.getCenter(text));
      await gesture.moveBy(const Offset(40, 0));
      await gesture.moveBy(const Offset(110, 0));
      await tester.pump();
      expect(tester.getTopLeft(text).dx, left);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(text, findsOneWidget);
    });

    testWidgets('the box has the button corner, folded and open', (
      tester,
    ) async {
      await pumpComposer(tester, size: const Size(400, 800));
      final box = find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).borderRadius == KRadius.sm,
      );
      expect(box, findsOneWidget);
      final folded = tester.getSize(box).height;
      await focusComposer(tester);
      expect(box, findsOneWidget);
      expect(tester.getSize(box).height, greaterThan(folded));
    });

    testWidgets('a failed send is sent again from the card', (tester) async {
      final setup = await pumpComposer(tester, size: _phone);
      await focusComposer(tester);
      setup.session.sendResult = const SendFailed();
      await typeInComposer(tester, 'hello');
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      setup.session.sendResult = null;
      await tester.tap(find.text('Send again'));
      await tester.pumpAndSettle();
      expect(setup.sends, ['send hello', 'send hello']);
      expect(setup.controller.text, isEmpty);
      expect(find.text('The message was not saved'), findsNothing);
    });

    testWidgets('struck chip blocks send', (tester) async {
      final handle = tester.ensureSemantics();
      final setup = await pumpComposer(tester);
      setup.container
          .read(fakeComposerSettingsProvider.notifier)
          .set(
            ComposerSettings(
              enabledGroups: AiToolGroup.values.toSet()
                ..remove(AiToolGroup.nowPlaying),
            ),
          );
      setup.container
          .read(chatAttachmentsProvider.notifier)
          .attach(const ChipPart(kind: ChipKind.nowPlaying));
      await tester.pump();
      expect(find.text('“Now playing” is off'), findsOneWidget);
      expect(byEnabledState('Send', enabled: false), findsOneWidget);
      // It goes with its chip, not with a ×.
      expect(byIconButton('Dismiss'), findsNothing);

      await tester.tap(find.text('Settings'));
      expect(setup.host.calls, ['openSettings /settings/ai/tools']);
      await tester.tap(byIconButton('Remove chip Now playing'));
      await tester.pump();
      expect(find.text('“Now playing” is off'), findsNothing);
      expect(byEnabledState('Send', enabled: true), findsOneWidget);
      handle.dispose();
    });

    testWidgets('a missing key opens the plugin settings page', (tester) async {
      final setup = await pumpComposer(tester, readiness: const ChatNeedsKey());
      expect(find.text('Claude needs an API key'), findsOneWidget);
      await tester.tap(find.text('Enter key'));
      expect(setup.host.calls, [
        'openSettings /settings/plugins/p/p1?section=config',
      ]);
    });

    testWidgets('no model: the button reads Choose a model and the note offers '
        'the picker', (tester) async {
      await pumpComposer(tester, readiness: const ChatNeedsModel());
      expect(find.text('No model chosen'), findsOneWidget);
      // The model button and the card's button.
      expect(find.text('Choose a model'), findsNWidgets(2));
    });

    testWidgets('a screen reader opens the options panel from the button', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpComposer(tester);
      tester.semantics.performAction(
        find.semantics.byLabel(RegExp('^Options for this chat:')),
        SemanticsAction.tap,
      );
      await tester.pumpAndSettle();
      expect(find.text('Options for this chat'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('a reinstalled plugin locks the field and offers the picker', (
      tester,
    ) async {
      await pumpComposer(tester, readiness: const ChatPluginReinstalled());
      expect(
        find.text("This chat's plugin was installed again"),
        findsOneWidget,
      );
      expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isTrue);
      await tester.tap(find.text('Choose a plugin'));
      await tester.pumpAndSettle();
      expect(find.text('Add an AI service…'), findsOneWidget);
    });

    testWidgets('a removed plugin keeps the text and offers the picker', (
      tester,
    ) async {
      await pumpComposer(tester, readiness: const ChatPluginRemoved());
      expect(find.text("This chat's plugin was removed"), findsOneWidget);
      expect(find.text('Choose a plugin'), findsOneWidget);
    });

    testWidgets('a model without tools gets no card and still sends', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpComposer(tester, plugins: [chatPlugin(tools: false)]);
      expect(find.byType(FilledButton), findsNothing);
      expect(find.textContaining('does not use tools'), findsNothing);
      expect(byEnabledState('Send', enabled: true), findsOneWidget);
      handle.dispose();
    });

    for (final (
          ChatReadiness readiness,
          String text,
          String action,
          String name,
        )
        in [
          (
            const ChatNeedsKey(),
            'Claude needs an API key',
            'Enter key',
            'Enter the API key of Claude',
          ),
          (
            const ChatNeedsModel(),
            'No model chosen',
            'Choose a model',
            'Choose a model for Claude',
          ),
          (
            const ChatNeedsConfig(['Preset', 'Base URL']),
            'Fill in Preset, Base URL',
            'Settings',
            'Open the settings of Claude',
          ),
          (
            const ChatPluginRemoved(),
            "This chat's plugin was removed",
            'Choose a plugin',
            'Choose another plugin',
          ),
          (
            const ChatPluginReinstalled(),
            "This chat's plugin was installed again",
            'Choose a plugin',
            'Choose another plugin',
          ),
        ]) {
      testWidgets('one card above the box, no ×: $text', (tester) async {
        final handle = tester.ensureSemantics();
        await pumpComposer(tester, size: _phone, readiness: readiness);
        final card = find.byType(ChatNoticeCard);
        final button = find.descendant(
          of: card,
          matching: find.widgetWithText(FilledButton, action),
        );
        expect(button, findsOneWidget);
        expect(find.text(text), findsOneWidget);
        expect(byIconButton('Dismiss'), findsNothing);
        expect(find.semantics.byLabel(name), findsOneWidget);
        // Announced when it appears.
        expect(
          find.semantics.byPredicate((n) => n.flagsCollection.isLiveRegion),
          findsOneWidget,
        );
        expect(
          tester.getRect(card).bottom,
          lessThanOrEqualTo(tester.getRect(find.byType(Composer)).top),
        );
        handle.dispose();
      });
    }

    for (final (String? skill, String text) in [
      ('Meaning', 'This skill needs a fix'),
      (null, 'Type something in {{input}}'),
    ]) {
      testWidgets('a leftover blank: $text', (tester) async {
        final setup = await pumpComposer(tester);
        setup.container
            .read(composerSendNoticeProvider.notifier)
            .set(
              NoticeMissingData([
                VariableIssue(const FillLeftoverInput(), skillName: skill),
              ]),
            );
        await tester.pumpAndSettle();
        expect(find.text(text), findsOneWidget);
        expect(byIconButton('Dismiss'), findsOneWidget);
        final open = find.widgetWithText(FilledButton, 'Settings');
        if (skill == null) {
          expect(open, findsNothing);
          return;
        }
        await tester.tap(open);
        expect(setup.host.calls, ['openSettings /settings/ai/skills']);
      });
    }

    testWidgets('200 % text puts the button under the text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpComposer(
        tester,
        size: const Size(360, 800),
        readiness: const ChatNeedsKey(),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester.getTopLeft(find.widgetWithText(FilledButton, 'Enter key')).dy,
        greaterThanOrEqualTo(
          tester.getBottomLeft(find.text('Claude needs an API key')).dy,
        ),
      );
    });

    testWidgets('200 % text: Send is reachable with six lines in a short '
        'chat', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpChatList(tester, size: const Size(360, 320));
      await tester.enterText(find.byType(TextField), 'a\nb\nc\nd\ne\nf');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byTooltip('Send').hitTestable(), findsOneWidget);
    });

    testWidgets('a short chat shows every chip row above a one-line field', (
      tester,
    ) async {
      final setup = await pumpChatList(tester, size: const Size(360, 460));
      final attachments = setup.container.read(
        chatAttachmentsProvider.notifier,
      );
      for (final name in ['One', 'Two', 'Three', 'Four']) {
        attachments.attach(
          ChipPart(
            kind: ChipKind.playlist,
            ref: name,
            label: 'A rather long playlist name $name',
          ),
        );
      }
      await tester.pumpAndSettle();
      final chips = tester.state<ScrollableState>(
        find
            .ancestor(
              of: find.byType(ContextChips),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(chips.position.viewportDimension, greaterThan(100));
      expect(chips.position.maxScrollExtent, 0);
    });

    // What a sideways phone with the keyboard open leaves the composer, and
    // a desktop panel as low.
    for (final (width, height) in [
      (800.0, 60.0),
      (800.0, 70.0),
      (1280.0, 70.0),
    ]) {
      for (final scale in [1.0, 2.0]) {
        for (final messages in [false, true]) {
          testWidgets(
            'a very low window keeps one live line: $width × $height, '
            'text ×$scale, ${messages ? 'with' : 'no'} messages',
            (tester) async {
              tester.platformDispatcher.textScaleFactorTestValue = scale;
              addTearDown(
                tester.platformDispatcher.clearTextScaleFactorTestValue,
              );
              final setup = await pumpChatList(tester, size: Size(width, 800));
              setup.container
                  .read(fakeChatBindingProvider.notifier)
                  .set(installId: 'p1', model: 'm1');
              setup.container
                  .read(fakeChatReadinessProvider.notifier)
                  .set(const ChatReady());
              if (messages) {
                await setup.setMessages(tester, [
                  chatMessage(1, role: AiMessageRole.user),
                  chatMessage(2),
                ]);
              }
              setup.container
                  .read(chatAttachmentsProvider.notifier)
                  .attach(const ChipPart(kind: ChipKind.nowPlaying));
              await tester.pumpAndSettle();
              await tester.enterText(find.byType(TextField), 'hello');
              await tester.pumpAndSettle();
              final field = tester.widget<TextField>(find.byType(TextField));
              const selection = TextSelection(baseOffset: 1, extentOffset: 3);
              field.controller!.selection = selection;
              final chips = find.descendant(
                of: find.byType(Composer),
                matching: find.byType(PromptChips),
              );
              expect(chips, messages ? findsOneWidget : findsNothing);

              tester.view.physicalSize = Size(width, height);
              await tester.pump();
              expect(tester.takeException(), isNull);
              expect(chips, findsNothing);
              expect(find.byType(ContextChips), findsNothing);
              // One line of bodyMedium (14 / 20) at the text size.
              expect(
                tester.getSize(find.byType(EditableText)).height,
                greaterThanOrEqualTo(20 * scale - 0.5),
              );
              expect(find.byType(EditableText).hitTestable(), findsOneWidget);
              expect(field.focusNode!.hasFocus, isTrue);
              expect(field.controller!.selection, selection);

              setup.session.setTurn(TurnState.streaming);
              await tester.pump();
              expect(find.byTooltip('Stop').hitTestable(), findsOneWidget);
              setup.session.setTurn(TurnState.idle);
              await tester.pump();

              tester.view.physicalSize = Size(width, 800);
              await tester.pump();
              expect(find.byType(ContextChips), findsOneWidget);
              expect(chips, messages ? findsOneWidget : findsNothing);
              expect(optionsButton, findsOneWidget);
              expect(field.focusNode!.hasFocus, isTrue);
              expect(field.controller!.text, 'hello');
              expect(field.controller!.selection, selection);

              tester.view.physicalSize = Size(width, height);
              await tester.pump();
              await tester.tap(find.byTooltip('Send').hitTestable());
              await tester.pump();
              expect(tester.takeException(), isNull);
              expect(setup.session.calls.where((c) => c.startsWith('send')), [
                'send hello',
              ]);
            },
          );
        }
      }
    }

    testWidgets('a refused send in a very low window closes the keyboard, so '
        'its card shows', (tester) async {
      final setup = await pumpChatList(tester, size: const Size(800, 360));
      setup.container
          .read(fakeChatBindingProvider.notifier)
          .set(installId: 'p1', model: 'm1');
      setup.container
          .read(fakeChatReadinessProvider.notifier)
          .set(const ChatReady());
      await tester.enterText(find.byType(TextField), 'hello');
      tester.view.viewInsets = const FakeViewPadding(bottom: 290);
      await tester.pumpAndSettle();
      final focus = tester.widget<TextField>(find.byType(TextField)).focusNode!;

      // Busy: refused without a card, the keyboard stays.
      setup.session.sendResult = const SendBusy();
      await tester.tap(find.byTooltip('Send').hitTestable());
      await tester.pump();
      expect(focus.hasFocus, isTrue);

      setup.session.sendResult = const SendOversize([AiVariable.queue]);
      await tester.tap(find.byTooltip('Send').hitTestable());
      await tester.pump();
      expect(focus.hasFocus, isFalse);
      // The keyboard goes with the focus.
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(byIconButton('Dismiss').hitTestable(), findsOneWidget);
      expect(find.text('hello'), findsOneWidget);

      // Busy again with that card still up and cut short: the keyboard stays.
      setup.session.sendResult = const SendBusy();
      focus.requestFocus();
      tester.view.viewInsets = const FakeViewPadding(bottom: 290);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Send').hitTestable());
      await tester.pump();
      expect(focus.hasFocus, isTrue);
    });

    // [height] is what the chat keeps above the keyboard.
    Future<TextField> refusedOverKeyboard(
      WidgetTester tester, {
      required double width,
      required double height,
      double scale = 1,
      String text = 'hello',
      bool again = false,
    }) async {
      // Tall enough that closing it gives every card below its whole height.
      const keyboard = 360.0;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final list = await pumpChatList(tester, size: Size(width, 1000));
      list.container
          .read(fakeChatBindingProvider.notifier)
          .set(installId: 'p1', model: 'm1');
      list.container
          .read(fakeChatReadinessProvider.notifier)
          .set(const ChatReady());
      await tester.enterText(find.byType(TextField), text);
      final field = tester.widget<TextField>(find.byType(TextField));
      const selection = TextSelection(baseOffset: 1, extentOffset: 3);
      field.controller!.selection = selection;
      list.session.sendResult = const SendOversize([AiVariable.queue]);
      Future<void> send() async {
        tester.view.physicalSize = Size(width, height + keyboard);
        tester.view.viewInsets = const FakeViewPadding(bottom: keyboard);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Send').hitTestable());
        await tester.pump();
      }

      await send();
      if (again) {
        // The card is still there; the keyboard comes back over it.
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pumpAndSettle();
        field.focusNode!.requestFocus();
        await tester.pump();
        await send();
      }
      return field;
    }

    void expectWholeCard(WidgetTester tester) {
      final card = find.byType(ChatNoticeCard);
      final scroll = tester.state<ScrollableState>(
        find.descendant(of: card, matching: find.byType(Scrollable)),
      );
      expect(scroll.position.maxScrollExtent, 0);
      expect(
        find
            .descendant(of: card, matching: find.byType(Text))
            .first
            .hitTestable(),
        findsOneWidget,
      );
      expect(byIconButton('Dismiss').hitTestable(), findsOneWidget);
    }

    for (final (width, height, scale, text, again) in [
      (800.0, 128.0, 1.0, 'hello', false),
      (800.0, 128.0, 1.0, 'hello', true),
      (800.0, 160.0, 1.0, 'a\nb\nc', false),
      (360.0, 300.0, 2.0, 'a\nb\nc\nd\ne\nf', false),
    ]) {
      testWidgets('a card cut short closes the keyboard: $width × $height, '
          'text ×$scale, ${text.split('\n').length} lines'
          '${again ? ', refused again' : ''}', (tester) async {
        final field = await refusedOverKeyboard(
          tester,
          width: width,
          height: height,
          scale: scale,
          text: text,
          again: again,
        );
        expect(field.focusNode!.hasFocus, isFalse);
        // The keyboard goes with the focus.
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expectWholeCard(tester);
        expect(field.controller!.text, text);
        expect(
          field.controller!.selection,
          const TextSelection(baseOffset: 1, extentOffset: 3),
        );
      });
    }

    testWidgets('a card that fits keeps the keyboard', (tester) async {
      final field = await refusedOverKeyboard(tester, width: 800, height: 500);
      await tester.pumpAndSettle();
      expect(field.focusNode!.hasFocus, isTrue);
      expectWholeCard(tester);
    });

    testWidgets('the prompt chips step aside when their row does not fit above '
        'the open box', (tester) async {
      final setup = await pumpChatList(tester, size: const Size(800, 800));
      setup.container
          .read(fakeChatBindingProvider.notifier)
          .set(installId: 'p1', model: 'm1');
      setup.container
          .read(fakeChatReadinessProvider.notifier)
          .set(const ChatReady());
      await setup.setMessages(tester, [
        chatMessage(1, role: AiMessageRole.user),
        chatMessage(2),
      ]);
      // A box in use: an idle one folds and drops the chips anyway.
      await tester.enterText(find.byType(TextField), 'hello');
      await tester.pumpAndSettle();
      final chips = find.descendant(
        of: find.byType(Composer),
        matching: find.byType(PromptChips),
      );
      expect(chips, findsOneWidget);
      tester.view.physicalSize = const Size(800, 130);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(chips, findsNothing);
      // Still the open box, not the one-line form.
      expect(optionsButton, findsOneWidget);
    });

    testWidgets('a suggested chip attaches on tap and its × removes it', (
      tester,
    ) async {
      final setup = await pumpComposer(tester);
      const chip = ChipPart(kind: ChipKind.nowPlaying);
      final attachments = setup.container.read(
        chatAttachmentsProvider.notifier,
      );
      attachments.setSuggestions(const [chip]);
      await tester.pump();
      await tester.tap(find.text('+ Now playing'));
      await tester.pump();
      expect(setup.container.read(chatAttachmentsProvider).attached, const [
        chip,
      ]);
      await tester.tap(byIconButton('Remove chip Now playing'));
      await tester.pump();
      expect(setup.container.read(chatAttachmentsProvider).attached, isEmpty);
    });
  });

  group('draft', () {
    testWidgets('the draft never keeps the IME composing range', (
      tester,
    ) async {
      final setup = await pumpComposer(tester);
      await typeInComposer(tester, '');
      setup.controller.value = const TextEditingValue(
        text: 'xin',
        selection: TextSelection.collapsed(offset: 3),
        composing: TextRange(start: 0, end: 3),
      );
      await tester.pump();
      final draft = setup.container.read(composerDraftProvider);
      expect(draft.text, 'xin');
      expect(draft.composing, TextRange.empty);
      // The field itself keeps composing: the draft write did not undo it.
      expect(
        setup.controller.value.composing,
        const TextRange(start: 0, end: 3),
      );
    });

    testWidgets('a send that ends after the chat left still clears the text', (
      tester,
    ) async {
      final setup = await pumpComposer(tester);
      setup.session.sendGate = Completer<void>();
      await typeInComposer(tester, 'hello');
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();
      expect(setup.sends, ['send hello']);

      // The chat leaves the screen (a panel swap) while the send runs.
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: setup.container,
          child: const MaterialApp(home: SizedBox()),
        ),
      );
      setup.session.sendGate!.complete();
      await tester.pump();
      await tester.pump();
      expect(setup.container.read(composerDraftProvider).text, isEmpty);
    });
  });
}
