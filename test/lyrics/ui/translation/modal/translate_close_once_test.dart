import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_status.dart';
import 'package:hilody/src/lyrics/state/translation/translation_services_provider.dart';
import 'package:hilody/src/lyrics/state/translation/translation_view.dart';
import 'package:hilody/src/plugins/data/store/plugin_config_store.dart'
    show ConfigWrite;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'translate_modal_host.dart';

/// 08-04, 08-R07: a sub-page that saves and then closes never closes the page
/// under it, whatever happens while the write runs.
void main() {
  Future<TranslateHost> openPage(WidgetTester tester, Finder row) async {
    final host = TranslateHost(tune: tuneOf());
    await host.turnOn();
    await host.open(tester);
    await tester.tap(row);
    await host.settle(tester);
    return host;
  }

  Finder serviceRow() => find.text('Google Translate').first;
  Finder targetRow() => find.bySemanticsLabel('Translate into Vietnamese');

  Future<void> expectModalStays(
    WidgetTester tester,
    TranslateHost host,
    String pageTitle,
  ) async {
    host.gate!.complete();
    await host.settle(tester);
    expect(find.text(pageTitle), findsNothing);
    expect(find.text('Translate lyrics'), findsOneWidget);
  }

  testWidgets('service: Back while saving closes only the page', (
    tester,
  ) async {
    final host = await openPage(tester, serviceRow());
    host.gate = Completer<void>();
    await tester.tap(find.text('Gemini Translate'));
    await tester.binding.handlePopRoute();
    await tester.pump();
    await expectModalStays(tester, host, 'Translation service');
  });

  testWidgets('service: a second tap while saving does nothing', (
    tester,
  ) async {
    final host = await openPage(tester, serviceRow());
    host.gate = Completer<void>();
    await tester.tap(find.text('Gemini Translate'));
    await tester.tap(find.text('Gemini Translate'));
    expect(host.calls, ['service:gemini']);
    await expectModalStays(tester, host, 'Translation service');
  });

  testWidgets('target: Back while saving closes only the page', (tester) async {
    final host = await openPage(tester, targetRow());
    host.gate = Completer<void>();
    await tester.tap(find.text('English'));
    await tester.binding.handlePopRoute();
    await tester.pump();
    await expectModalStays(tester, host, 'Translate into');
  });

  testWidgets('target: a second tap while saving does nothing', (tester) async {
    final host = await openPage(tester, targetRow());
    host.gate = Completer<void>();
    await tester.tap(find.text('English'));
    await tester.tap(find.text('English'));
    expect(host.calls, ['target:en']);
    await expectModalStays(tester, host, 'Translate into');
  });

  testWidgets('tuning: "Done" twice while the note saves closes once', (
    tester,
  ) async {
    final host = TranslateHost(tune: tuneOf());
    host.setServices(
      const TranslateServices(all: [google, gemini], current: gemini),
    );
    await host.turnOn();
    host.setView(
      const TranslationView(
        status: TranslationStatus.ready(),
        installId: 'gemini',
      ),
    );
    await host.open(tester);
    await tester.ensureVisible(find.text('AI tuning'));
    await tester.pump();
    await tester.tap(find.text('AI tuning'));
    await host.settle(tester);
    await tester.enterText(find.byType(TextField), 'short lines');
    await tester.pump();
    host.gate = Completer<void>();
    await tester.ensureVisible(find.text('Done'));
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.tap(find.text('Done'));
    // The second tap asked for nothing: the page waits for the first.
    await tester.pump();
    expect(find.text('Done'), findsOneWidget);
    await expectModalStays(tester, host, 'AI tuning settings');
    expect(find.text('Done'), findsNothing);
  });

  Future<TranslateHost> openTune(WidgetTester tester) async {
    final host = TranslateHost(tune: tuneOf());
    host.setServices(
      const TranslateServices(all: [google, gemini], current: gemini),
    );
    await host.turnOn();
    host.setView(
      const TranslationView(
        status: TranslationStatus.ready(),
        installId: 'gemini',
      ),
    );
    await host.open(tester);
    await tester.ensureVisible(find.text('AI tuning'));
    await tester.pump();
    await tester.tap(find.text('AI tuning'));
    await host.settle(tester);
    return host;
  }

  /// The header's Back, delivered after the save has already closed the page
  /// and before the next frame.
  Future<void> expectLateBackStays(
    WidgetTester tester,
    TranslateHost host,
    Finder save,
  ) async {
    final back = tester
        .widget<KSheetBackHeader>(find.byType(KSheetBackHeader))
        .onBack;
    host.gate = Completer<void>();
    await tester.ensureVisible(save);
    await tester.pump();
    await tester.tap(save);
    host.gate!.complete();
    await tester.idle();
    back();
    await host.settle(tester);
    expect(find.byType(KSheetBackHeader), findsNothing);
    expect(find.text('Translate lyrics'), findsOneWidget);
  }

  testWidgets('service: a late Back closes nothing more', (tester) async {
    final host = await openPage(tester, serviceRow());
    await expectLateBackStays(tester, host, find.text('Gemini Translate'));
  });

  testWidgets('target: a late Back closes nothing more', (tester) async {
    final host = await openPage(tester, targetRow());
    await expectLateBackStays(tester, host, find.text('English'));
  });

  testWidgets('tuning: a late Back closes nothing more', (tester) async {
    final host = await openTune(tester);
    await tester.enterText(find.byType(TextField), 'short lines');
    await tester.pump();
    await expectLateBackStays(tester, host, find.text('Done'));
  });

  testWidgets('tuning: "Done" waits for the write of a note that lost focus; '
      'a refused one is tried again', (tester) async {
    final host = await openTune(tester);
    await tester.enterText(find.byType(TextField), 'short lines');
    await tester.pump();
    host.gate = Completer<void>();
    host.write = ConfigWrite.failed;
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    expect(host.calls, ['note:short lines']);
    await tester.ensureVisible(find.text('Done'));
    await tester.pump();
    await tester.tap(find.text('Done'));
    await host.settle(tester);
    expect(find.text('Done'), findsOneWidget);
    host.gate!.complete();
    await host.settle(tester);
    expect(find.text('Done'), findsOneWidget, reason: 'the note is not saved');
    host.write = ConfigWrite.written;
    await tester.tap(find.text('Done'));
    await host.settle(tester);
    expect(host.calls.last, 'note:short lines');
    expect(host.calls, hasLength(2));
    expect(find.text('Done'), findsNothing);
  });

  testWidgets('tuning: "Done" also writes what was typed during a write', (
    tester,
  ) async {
    final host = await openTune(tester);
    final first = host.gate = Completer<void>();
    await tester.enterText(find.byType(TextField), 'a');
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    final second = host.gate = Completer<void>();
    await tester.enterText(find.byType(TextField), 'ab');
    await tester.pump();
    await tester.ensureVisible(find.text('Done'));
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pump();
    expect(host.calls, ['note:a'], reason: 'one write at a time');
    first.complete();
    await host.settle(tester);
    expect(host.calls, ['note:a', 'note:ab']);
    expect(find.text('Done'), findsOneWidget);
    final route = ModalRoute.of(tester.element(find.text('Done')))!;
    second.complete();
    await host.settle(tester);
    expect(route.isActive, isFalse);
    // The pop can start on the last frame of settle while the field scrolls.
    await tester.pumpAndSettle();
    expect(find.text('Done'), findsNothing);
  });

  testWidgets('tuning: the stored note of an earlier write never replaces the '
      'one being written', (tester) async {
    final host = await openTune(tester);
    await tester.enterText(find.byType(TextField), 'ab');
    await tester.pump();
    final gate = host.gate = Completer<void>();
    host.write = ConfigWrite.failed;
    await tester.ensureVisible(find.text('Done'));
    await tester.pump();
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    host.setTune(tuneOf(note: 'a'));
    await host.settle(tester);
    gate.complete();
    await host.settle(tester);
    expect(find.text('ab'), findsOneWidget);
    host.write = ConfigWrite.written;
    await tester.tap(find.text('Done'));
    await host.settle(tester);
    expect(host.calls, ['note:ab', 'note:ab']);
  });
}
