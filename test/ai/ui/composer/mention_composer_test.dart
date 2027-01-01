import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/conversation/track_ref_snapshot.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/domain/settings/prompt_template.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/domain/variables/mention.dart';
import 'package:hilody/src/ai/domain/variables/variable_catalog.dart';
import 'package:hilody/src/ai/state/chat_attachments.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/ai/state/chat_view/composer_draft.dart';
import 'package:hilody/src/ai/state/chat_view/composer_inputs.dart';
import 'package:hilody/src/ai/ui/composer/composer_text_controller.dart';
import 'package:hilody/src/ai/ui/composer/mention_list.dart';
import 'package:hilody_ui/hilody_ui.dart' show KEscClaim, KSuggestionList;
import 'package:material_ui/material_ui.dart';

import '../../../support/hilody_ui_finders.dart' show byEnabledState;
import '../../../support/icon_button_finders.dart';
import '../support/chat_ui_support.dart';
import 'composer_harness.dart';

const _divide = ChipPart(kind: ChipKind.album, ref: 'd', label: 'Divide');
const _picked = ChipPart(
  kind: ChipKind.songs,
  tracks: [TrackRefSnapshot(trackId: 1, title: 'Happier')],
);

ChatAttachmentsNotifier _chips(ComposerSetup s) =>
    s.container.read(chatAttachmentsProvider.notifier);

void _write(ComposerSetup s, String text) => s.container
    .read(composerDraftProvider.notifier)
    .set(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
    );

Future<void> _send(WidgetTester t) async {
  await t.tap(find.byTooltip('Send'));
  await t.pumpAndSettle();
}

Set<String> _warned(ComposerSetup s) =>
    (s.controller as ComposerTextController).warned;

void main() {
  group('what is sent follows the text', () {
    Future<ComposerSetup> pump(WidgetTester t) async {
      final s = await pumpComposer(t);
      _chips(s).attach(_divide);
      return s;
    }

    testWidgets('a name sends its chip, once, and only while it is written', (
      t,
    ) async {
      final s = await pump(t);
      for (final (text, names) in [
        ('@Divide and @Divide', ['@Divide']),
        ('@Divde', <String>[]),
        // Undo, or a paste from the bubble, after the field was emptied.
        ('compare @Divide', ['@Divide']),
        ('compare @Divide', ['@Divide']),
      ]) {
        _write(s, text);
        await t.pump();
        await _send(t);
        expect(s.session.mentions!.keys, names, reason: text);
        expect(s.controller.text, isEmpty);
      }
    });

    testWidgets('@selected typed out means the songs selected now, put back '
        'whole it keeps its own', (t) async {
      final s = await pump(t);
      const other = ChipPart(
        kind: ChipKind.songs,
        tracks: [TrackRefSnapshot(trackId: 99, title: 'Other')],
      );
      ChipPart? meant() => s.container
          .read(chatAttachmentsProvider)
          .mentionsIn(s.controller.text)['@selected'];
      _chips(s)
        ..setSuggestions([_picked])
        ..attach(_picked);
      _write(s, 'play @selected');
      _chips(s).setSuggestions(const [other]);
      _write(s, 'play ');
      _write(s, 'play @selected');
      expect(meant(), _picked);

      for (final [broken, whole] in [
        ['play @selectedx', 'play @selected'],
        ['play @Divide', 'play @selected @Divide'],
      ]) {
        _write(s, whole);
        _write(s, broken);
        _write(s, whole);
        expect(meant(), _picked, reason: broken);
      }

      _write(s, 'play @selecte');
      _write(s, 'play @selected');
      expect(meant(), other);

      // Also when the name is in no message yet, or was given up.
      _write(s, '');
      _chips(s).setSuggestions([_picked]);
      _write(s, '@selecte');
      expect(meant(), isNull);
      _write(s, '@selected');
      expect(meant(), _picked);
    });

    testWidgets('@selected is free once sent, unless it is written again '
        'meanwhile', (t) async {
      final s = await pump(t);
      _chips(s).attach(_picked);
      _write(s, '@selected');
      await t.pump();
      await _send(t);
      expect(s.session.mentions!.keys, ['@selected']);
      _write(s, '@selected');
      await t.pump();
      await _send(t);
      expect(s.session.mentions, isEmpty);

      _chips(s).attach(_picked);
      s.session.sendGate = Completer<void>();
      _write(s, '@selected');
      await t.pump();
      await t.tap(find.byTooltip('Send'));
      await t.pump();
      _write(s, '@selected and more');
      s.session.sendGate!.complete();
      await t.pumpAndSettle();
      expect(
        s.container.read(chatAttachmentsProvider).named,
        contains('@selected'),
      );
    });

    testWidgets('a send that ends after the chat left still frees @selected', (
      t,
    ) async {
      final s = await pump(t);
      _chips(s).attach(_picked);
      s.session.sendGate = Completer<void>();
      _write(s, '@selected');
      await t.pump();
      await t.tap(find.byTooltip('Send'));
      await t.pump();
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: s.container,
          child: const MaterialApp(home: SizedBox()),
        ),
      );
      s.session.sendGate!.complete();
      await t.pump();
      await t.pump();
      expect(s.container.read(composerDraftProvider).text, isEmpty);
      expect(s.container.read(chatAttachmentsProvider).named.keys, ['@Divide']);
    });

    testWidgets('a saved prompt takes no chip it does not name', (t) async {
      final s = await pumpComposer(t, promptChips: true);
      _chips(s).attach(_divide);
      s.container
          .read(fakeComposerSettingsProvider.notifier)
          .set(
            ComposerSettings(
              prompts: const [PromptTemplate(label: 'Say hi', body: 'Say hi')],
            ),
          );
      _write(s, '@Divide');
      await t.pump();
      _write(s, '');
      await t.pump();
      await t.tap(find.text('Say hi'));
      await t.pump();
      expect(s.sends, ['send Say hi']);
      expect(s.session.mentions, isEmpty);
    });
  });

  group('a mention that cannot be sent', () {
    const refused = SendMissingData([
      ChipUnavailable(_divide, 'kept from the AI', notForAi: true),
    ]);

    testWidgets('a source kept from the AI blocks until the mention is '
        'deleted', (t) async {
      final s = await pumpComposer(t);
      _chips(s).attach(_divide);
      s.session.sendResult = refused;
      await t.tap(find.byType(TextField));
      await typeInComposer(t, 'about @Divide');
      expect(_warned(s), isEmpty);
      for (var i = 0; i < 2; i++) {
        await _send(t);
        expect(s.session.mentions!.keys, ['@Divide']);
        expect(s.controller.text, 'about @Divide');
        expect(_warned(s), {'@Divide'});
        expect(
          find.text('This source does not let the AI use its data'),
          findsOneWidget,
        );
      }
      await t.sendKeyEvent(LogicalKeyboardKey.backspace);
      await t.pumpAndSettle();
      expect(s.controller.text, 'about ');
      expect(_warned(s), isEmpty);
      s.session.sendResult = null;
      await _send(t);
      expect(s.session.mentions, isEmpty);
    });

    testWidgets('after it, the short version still names the others', (
      t,
    ) async {
      final s = await pumpComposer(t);
      _chips(s).attach(_divide);
      s.session.sendResult = refused;
      await typeInComposer(t, '@nowplaying {{queue}} @Divide');
      await _send(t);
      await typeInComposer(t, '@nowplaying {{queue}} ');
      s.session.sendResult = const SendOversize([AiVariable.queue]);
      await _send(t);
      s.session.sendResult = null;
      s.session.mentions = null;
      await t.tap(find.widgetWithText(FilledButton, 'Send 50 songs'));
      await t.pump();
      expect(s.sends.last, 'send short @nowplaying {{queue}} ');
      expect(s.session.mentions!.keys, ['@nowplaying']);
    });

    testWidgets('a tool that is off blocks Send and warns its mention', (
      t,
    ) async {
      final s = await pumpComposer(t);
      s.container
          .read(fakeComposerSettingsProvider.notifier)
          .set(
            ComposerSettings(
              enabledGroups: AiToolGroup.values.toSet()
                ..remove(AiToolGroup.nowPlaying),
            ),
          );
      await t.tap(find.byType(TextField));
      await typeInComposer(t, '@nowplaying');
      await t.pumpAndSettle();
      expect(find.text('“Now playing” is off'), findsOneWidget);
      expect(byEnabledState('Send', enabled: false), findsOneWidget);
      expect(_warned(s), {'@nowplaying'});
      // It goes with its mention, not with a ×.
      expect(byIconButton('Dismiss'), findsNothing);
      await t.tap(find.text('Settings'));
      expect(s.host.calls, ['openSettings /settings/ai/tools']);
      await t.tap(find.byType(TextField));
      await t.sendKeyEvent(LogicalKeyboardKey.backspace);
      await t.pumpAndSettle();
      expect(s.controller.text, isEmpty);
      expect(find.text('“Now playing” is off'), findsNothing);
    });
  });

  group('the @ list', () {
    const playing = ChipPart(kind: ChipKind.nowPlaying, label: 'Shape of You');

    Future<ComposerSetup> pump(
      WidgetTester t, {
      List<ChipPart> offers = const [playing, _picked, _divide],
    }) async {
      final s = await pumpComposer(t);
      _chips(s).setSuggestions(offers);
      await t.pump();
      await t.tap(find.byType(TextField));
      await t.pump();
      return s;
    }

    Finder list() => find.byType(KSuggestionList<ChipPart>);

    Future<void> type(WidgetTester t, String text) async {
      await typeInComposer(t, text);
      await t.pumpAndSettle();
    }

    testWidgets('offers each thing under its name; a tap writes it', (t) async {
      final s = await pump(t);
      await type(t, 'compare @');
      for (final line in [
        '@nowplaying',
        'Now playing · Shape of You',
        '@selected',
        '1 song selected',
        '@Divide',
        'Open album',
      ]) {
        expect(find.text(line), findsOneWidget, reason: line);
      }
      await t.tap(find.text('@Divide'));
      await t.pumpAndSettle();
      expect(s.controller.text, 'compare @Divide ');
      expect(s.controller.selection.baseOffset, 16);
      expect(list(), findsNothing);
      await _send(t);
      expect(s.session.mentions, {'@Divide': _divide});
    });

    testWidgets('filters by name and line, also as a Telex keyboard spells it; '
        'no match closes and Enter sends', (t) async {
      final s = await pump(t);
      for (final query in ['@now', '@nơ', '@shape']) {
        await type(t, query);
        expect(find.text('@nowplaying'), findsOneWidget, reason: query);
        expect(find.text('@Divide'), findsNothing, reason: query);
      }
      await type(t, '@zz');
      expect(list(), findsNothing);
      await pressEnter(t);
      expect(s.sends, ['send @zz']);
    });

    test('in Vietnamese, "bai" and a Telex "nơ" find the playing song', () {
      final vi = lookupAppLocalizations(const Locale('vi'));
      for (final query in ['bai', 'now', 'nơ', 'nơpl']) {
        expect(
          mentionMatches(vi, const [playing, _divide], mentionBase, query),
          [playing],
          reason: query,
        );
      }
    });

    testWidgets('stays shut inside a word and at the end of a mention', (
      t,
    ) async {
      final s = await pump(t);
      _chips(s).attach(_divide);
      for (final text in ['x@now', 'see @Divide']) {
        await type(t, text);
        expect(list(), findsNothing, reason: text);
      }
    });

    testWidgets('stays shut while the model answers', (t) async {
      final s = await pump(t);
      s.session.setTurn(TurnState.streaming);
      await t.pump();
      await type(t, '@');
      expect(list(), findsNothing);
    });

    testWidgets('a choice made while composing replaces the word once', (
      t,
    ) async {
      final s = await pump(t);
      s.controller.value = const TextEditingValue(
        text: '@Div',
        selection: TextSelection.collapsed(offset: 4),
        composing: TextRange(start: 1, end: 4),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('@Divide'));
      await t.pumpAndSettle();
      expect(s.controller.text, '@Divide ');
      expect(s.controller.value.composing, TextRange.empty);
    });

    testWidgets('desktop: arrows move, Enter chooses and sends nothing', (
      t,
    ) async {
      final s = await pump(t);
      await type(t, '@');
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pump();
      await pressEnter(t);
      expect(s.controller.text, '@selected ');
      expect(s.sends, isEmpty);
    });

    testWidgets('a second thing of the same name is listed apart', (t) async {
      final s = await pump(
        t,
        offers: const [
          ChipPart(kind: ChipKind.album, ref: '2', label: 'Divide'),
        ],
      );
      _chips(s).attach(_divide);
      await type(t, '@');
      expect(find.text('@Divide (2)'), findsOneWidget);
    });

    testWidgets('with nothing to offer it says how, and Esc closes only the '
        'list', (t) async {
      final s = await pump(t, offers: const []);
      var back = 0;
      bool goBack(KeyEvent event) {
        if (event is KeyDownEvent) KEscClaim.later(event, () => back++);
        return false;
      }

      HardwareKeyboard.instance.addHandler(goBack);
      addTearDown(() => HardwareKeyboard.instance.removeHandler(goBack));
      await type(t, '@');
      expect(
        find.text(
          'Play a song, open an album or select a few songs to bring them in '
          'here.',
        ),
        findsOneWidget,
      );
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(list(), findsNothing);
      expect(back, 0);
      expect(s.controller.text, '@');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(back, 1);
    });
  });
}
