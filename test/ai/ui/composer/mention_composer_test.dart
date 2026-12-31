import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/conversation/track_ref_snapshot.dart';
import 'package:hilody/src/ai/domain/settings/prompt_template.dart';
import 'package:hilody/src/ai/domain/settings/tool_groups.dart';
import 'package:hilody/src/ai/domain/variables/variable_catalog.dart';
import 'package:hilody/src/ai/state/chat_attachments.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/ai/state/chat_view/composer_draft.dart';
import 'package:hilody/src/ai/state/chat_view/composer_inputs.dart';
import 'package:hilody/src/ai/ui/composer/composer_text_controller.dart';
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
}
