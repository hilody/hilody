import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/domain/output/chat_readiness.dart';
import 'package:hilody/src/ai/state/chat_view/composer_inputs.dart';
import 'package:hilody/src/ai/ui/auto_mode_confirm.dart';
import 'package:hilody/src/ai/ui/chat_auto_confirm_provider.dart';
import 'package:hilody/src/ai/ui/composer/model_picker.dart'
    show contextSizeText;
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show KChip, KIcons, KModal, SelectionRow;
import 'package:material_ui/material_ui.dart';

import '../../../support/hilody_ui_finders.dart';
import '../../../support/memory_settings_store.dart';
import '../support/chat_ui_support.dart';
import 'composer_harness.dart';

const _title = 'Options for this chat';

final _plugins = [
  chatPlugin(),
  chatPlugin(id: 'p2', name: 'Gemini', readiness: const ChatNeedsKey()),
];

void main() {
  group('plugin picker', () {
    testWidgets('selected rows via bySemanticsSelected', (tester) async {
      final handle = tester.ensureSemantics();
      final setup = await pumpComposer(tester, plugins: _plugins);
      await openOptions(tester, 'AI service');

      // The panel's row and the picker's title.
      expect(find.text('AI service'), findsNWidgets(2));
      expect(bySemanticsSelected('Claude'), findsOneWidget);
      expect(bySemanticsSelected('Gemini'), findsNothing);
      expect(find.text('API key set'), findsOneWidget);
      expect(find.text('Needs an API key'), findsOneWidget);
      expect(
        find.text('Applies from the next message. History stays as it is.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Gemini'));
      await tester.pumpAndSettle();
      expect(setup.session.calls, contains('switchPlugin p2'));
      handle.dispose();
    });

    testWidgets('the footer opens the plugin store', (tester) async {
      final setup = await pumpComposer(tester, plugins: _plugins);
      await openOptions(tester, 'AI service');
      await tester.tap(find.text('Add an AI service…'));
      await tester.pumpAndSettle();
      expect(setup.host.calls, ['openSettings /settings/plugins?kind=aiChat']);
      expect(find.text('Add an AI service…'), findsNothing);
      expect(find.text(_title), findsNothing);
    });

    testWidgets('the phone shows it as a sheet', (tester) async {
      await pumpComposer(tester, size: const Size(400, 800), plugins: _plugins);
      await focusComposer(tester);
      await openOptions(tester, 'AI service');
      expect(find.text('Gemini'), findsOneWidget);
      expect(find.text('Add an AI service…'), findsOneWidget);
    });

    testWidgets('reinstalled sole plugin can be picked again', (tester) async {
      final setup = await pumpComposer(
        tester,
        readiness: const ChatPluginReinstalled(),
        plugins: [chatPlugin()],
      );
      await openOptions(tester, 'AI service');
      // A reinstalled plugin reads as gone, on the button and in the panel.
      expect(find.text('Choose an AI service'), findsNWidgets(2));
      await tester.tap(find.text('Claude'));
      await tester.pumpAndSettle();
      expect(setup.session.calls, contains('switchPlugin p1'));
    });
  });

  group('permission rows', () {
    testWidgets('selected rows via bySemanticsSelected', (tester) async {
      final handle = tester.ensureSemantics();
      final setup = await pumpComposer(tester);
      await openOptions(tester);

      expect(bySemanticsSelected('Ask first'), findsOneWidget);
      expect(bySemanticsSelected('Read only'), findsNothing);
      expect(find.text(_title), findsOneWidget);
      expect(find.text('Permission'), findsOneWidget);

      // Read only needs no confirmation.
      await tester.tap(find.text('Read only'));
      await tester.pumpAndSettle();
      expect(setup.session.calls, contains('permission readOnly'));
      expect(find.text(_title), findsOneWidget);
      expect(bySemanticsSelected('Read only'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('Tự động uses the shared confirm; cancel keeps the old '
        'permission, confirm puts ⚡ on the button', (tester) async {
      final scopes = <AutoModeScope>[];
      var allow = false;
      final setup = await pumpComposer(
        tester,
        overrides: [
          chatAutoModeConfirmProvider.overrideWithValue((
            context,
            ref, {
            required scope,
          }) async {
            scopes.add(scope);
            return allow;
          }),
        ],
      );
      await openOptions(tester);

      // Cancel: the panel stays, nothing changes.
      await tester.tap(find.text('Automatic'));
      await tester.pumpAndSettle();
      expect(scopes, [AutoModeScope.conversation]);
      expect(find.text(_title), findsOneWidget);
      expect(
        setup.session.calls.where((c) => c.startsWith('permission')),
        isEmpty,
      );

      final bolt = find.descendant(
        of: optionsButton,
        matching: find.byIcon(KIcons.bolt),
      );
      expect(bolt, findsNothing);
      // Confirm: the permission changes and the panel stays.
      allow = true;
      await tester.tap(find.text('Automatic'));
      await tester.pumpAndSettle();
      expect(scopes, hasLength(2));
      expect(find.text(_title), findsOneWidget);
      expect(setup.session.calls, contains('permission auto'));
      expect(bolt, findsOneWidget);
    });
  });

  group('permission picker with the default confirm', () {
    testWidgets(
      'Tự động asks through the shared dialog; cancel changes nothing',
      (tester) async {
        final store = MemorySettingsStore();
        final setup = await pumpComposer(
          tester,
          overrides: [settingsStoreProvider.overrideWithValue(store)],
        );
        await openOptions(tester);
        await tester.tap(find.text('Automatic'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text(_title), findsOneWidget);
        expect(
          setup.session.calls.where((c) => c.startsWith('permission')),
          isEmpty,
        );
        expect(store.read('ai.auto_ask'), isNull);
      },
    );

    testWidgets(
      'mobile: Turn on Automatic? opens centered over the options sheet with 1 dark barrier and Mochy parent recede',
      (tester) async {
        final store = MemorySettingsStore();
        await pumpComposer(
          tester,
          size: const Size(400, 800),
          overrides: [settingsStoreProvider.overrideWithValue(store)],
        );
        await focusComposer(tester);
        await openOptions(tester);

        final sheets = find.byType(BottomSheet);
        expect(sheets, findsOneWidget);
        final pickerWidth = tester.getRect(sheets.first).width;

        await tester.tap(find.text('Automatic'));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsOneWidget);
        expect(sheets, findsOneWidget);
        final dimBarriers = tester
            .widgetList<ModalBarrier>(find.byType(ModalBarrier))
            .where((b) => (b.color?.a ?? 0) > 0.01)
            .toList();
        expect(dimBarriers, hasLength(1));
        expect(
          tester.getRect(sheets.first).width,
          closeTo(pickerWidth * KModal.sheetRecedeScale, 0.5),
        );

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(sheets, findsOneWidget);
        expect(tester.getRect(sheets.first).width, closeTo(pickerWidth, 0.5));
      },
    );
  });

  group('model picker', () {
    testWidgets('model list = options + custom choices with capability tags', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final setup = await pumpComposer(tester);
      await openOptions(tester, 'Model');

      expect(find.text('Model · Claude'), findsOneWidget);
      expect(find.text('Applies from the next message.'), findsOneWidget);
      expect(find.text('Model 1'), findsOneWidget);
      expect(find.text('Model 2'), findsOneWidget);
      expect(bySemanticsSelected('Model 1'), findsOneWidget);
      // Tags: images, tools, context; a custom model says so.
      expect(find.widgetWithText(KChip, 'Images'), findsNWidgets(2));
      expect(find.widgetWithText(KChip, 'Tools'), findsNWidgets(2));
      expect(find.widgetWithText(KChip, '200K'), findsOneWidget);
      expect(find.widgetWithText(KChip, '32K'), findsOneWidget);
      expect(find.widgetWithText(KChip, 'Custom'), findsOneWidget);
      // The model without images / tools shows those chips dimmed, said aloud.
      // The tags are spoken once, in the label; no second copy as a hint.
      final row = tester.getSemantics(
        find.ancestor(
          of: find.text('Model 2'),
          matching: find.byType(SelectionRow),
        ),
      );
      expect(
        row.label,
        'Model 2\nImages: unavailable\nTools: unavailable\n32K\nCustom',
      );
      expect(row.hint, isEmpty);

      await tester.tap(find.text('Model 2'));
      await tester.pumpAndSettle();
      expect(setup.session.calls, contains('switchModel m2'));
      expect(find.text(_title), findsOneWidget);
      expect(find.text('Model 2'), findsNothing);
      handle.dispose();
    });

    testWidgets('a request from an error card opens it', (tester) async {
      final setup = await pumpComposer(tester);
      setup.container.read(modelPickerRequestProvider.notifier).request();
      await tester.pumpAndSettle();
      expect(find.text('Model 2'), findsOneWidget);
      expect(setup.container.read(modelPickerRequestProvider), isFalse);
    });
  });

  group('locks', () {
    testWidgets('pickers locked while streaming', (tester) async {
      final setup = await pumpComposer(tester, plugins: _plugins);
      setup.session.setTurn(TurnState.streaming);
      await tester.pump();

      await tester.tap(optionsButton);
      await tester.pumpAndSettle();
      expect(find.text(_title), findsNothing);

      // A request meanwhile is dropped, not kept for later.
      setup.container.read(modelPickerRequestProvider.notifier).request();
      await tester.pumpAndSettle();
      expect(find.text('Model 2'), findsNothing);
      expect(setup.container.read(modelPickerRequestProvider), isFalse);
    });

    testWidgets('pickers stay on while a card waits for the user', (
      tester,
    ) async {
      final setup = await pumpComposer(tester);
      setup.session.setTurn(TurnState.awaitingConfirm);
      await tester.pump();
      await openOptions(tester);
      expect(find.text(_title), findsOneWidget);
    });
  });

  group('options panel', () {
    testWidgets('another service: the panel stays and the Model row shows its '
        'model', (tester) async {
      await pumpComposer(
        tester,
        plugins: [
          chatPlugin(),
          chatPlugin(id: 'p2', name: 'Gemini', defaultModel: 'm2'),
        ],
      );
      // A chat whose model is its plugin's own.
      await openOptions(tester, 'AI service');
      await tester.tap(find.text('Gemini'));
      await tester.pumpAndSettle();

      expect(find.text(_title), findsOneWidget);
      expect(find.text('Add an AI service…'), findsNothing);
      expect(find.text('m1'), findsNothing);
      // The row and the button.
      expect(find.text('m2'), findsNWidgets(2));
    });

    testWidgets('a gone plugin: choose a service, the Model row is dimmed, and '
        'another service brings the chat back', (tester) async {
      final handle = tester.ensureSemantics();
      final setup = await pumpComposer(
        tester,
        readiness: const ChatPluginRemoved(),
      );
      setup.container
          .read(fakeChatBindingProvider.notifier)
          .set(installId: 'gone', model: null);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: optionsButton,
          matching: find.text('Choose an AI service'),
        ),
        findsOneWidget,
      );

      await openOptions(tester);
      // The button and the service row.
      expect(find.text('Choose an AI service'), findsNWidgets(2));
      expect(
        tester.getSemantics(find.text('Model')),
        isSemantics(isEnabled: false),
      );
      await tester.tap(find.text('Model'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text('Model · Claude'), findsNothing);

      await tester.tap(find.text('AI service'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Claude'));
      await tester.pumpAndSettle();
      expect(setup.session.calls, contains('switchPlugin p1'));
      setup.container
          .read(fakeChatReadinessProvider.notifier)
          .set(const ChatReady());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Model'));
      await tester.pumpAndSettle();
      expect(find.text('Model · Claude'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('desktop: Esc closes one layer at a time', (tester) async {
      await pumpComposer(tester);
      await openOptions(tester, 'Model');
      expect(find.text('Model · Claude'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Model · Claude'), findsNothing);
      expect(find.text(_title), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text(_title), findsNothing);
    });

    testWidgets('200 % text on 320: the panel scrolls without overflow', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpComposer(tester, size: const Size(320, 640));
      await focusComposer(tester);
      await openOptions(tester);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text('Automatic'),
        100,
        scrollable: find
            .descendant(
              of: find.byType(BottomSheet),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Automatic').hitTestable(), findsOneWidget);
    });
  });

  test('contextSizeText uses the locale decimal separator', () {
    expect(contextSizeText(1500000), '1.5M');
    expect(contextSizeText(1500000, 'vi'), '1,5M');
    expect(contextSizeText(1000000, 'vi'), '1M');
    expect(contextSizeText(12500, 'vi'), '12,5K');
    expect(contextSizeText(200000, 'vi'), '200K');
  });
}
