import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_status.dart';
import 'package:hilody/src/lyrics/state/translation/translation_services_provider.dart';
import 'package:hilody/src/lyrics/state/translation/translation_view.dart';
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
}
