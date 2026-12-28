import 'package:flutter/services.dart';
import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody/src/plugins/state/web_session_provider.dart';
import 'package:hilody/src/screens/plugins/web/web_page_host.dart';

import '../../../support/icon_button_finders.dart';
import 'web_page_support.dart';

const _title = 'Clear website data';

void main() {
  Future<WebRig> openMenu(WidgetTester tester) async {
    final rig = WebRig(tester);
    await rig.open(textScale: 2);
    await rig.commit('${homeUrl}a');
    await rig.tap('Options');
    return rig;
  }

  /// The row can be below the fold of the sheet at large text.
  Future<void> chooseClear(WebRig rig) async {
    await rig.tester.ensureVisible(find.text(_title));
    await rig.settle();
    await rig.tester.tap(find.text(_title));
    await rig.settle();
  }

  testWidgets('the menu has its rows in order, none twice', (tester) async {
    final rig = await openMenu(tester);
    const rows = ['Reload', 'Copy link', _title];
    final tops = [
      for (final title in rows) tester.getTopLeft(find.text(title)).dy,
    ];
    expect(tops, [...tops]..sort());
    // Minimise needs a shell with a place to shrink into
    // (web_page_minimise_test); the other two moved to the pill.
    for (final gone in ['Minimise', 'Open in browser', 'Share link…']) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
    expect(find.text('Coming soon'), findsNothing);
    await rig.systemBack();

    rig.view.params.onLoadStart!(rig.view.controller, WebUri(homeUrl));
    await rig.settle();
    await rig.tap('Options');
    expect(find.text('Stop loading'), findsOneWidget);
    expect(find.text('Reload'), findsNothing);
  });

  testWidgets('copy link uses the address on screen', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    final rig = await openMenu(tester);
    await tester.tap(find.text('Copy link'));
    await rig.settle();
    expect(copied, ['${homeUrl}a']);
    expect(find.text('Link copied'), findsOneWidget);
  });

  testWidgets('cancelling the question clears nothing', (tester) async {
    final rig = await openMenu(tester);
    rig.web.log.clear();
    await chooseClear(rig);
    await tester.tap(find.text('Cancel'));
    await rig.settle();

    expect(rig.web.log, isNot(contains('dispose')));
    expect(rig.web.views, hasLength(1));
  });

  testWidgets('clearing destroys the page first, then opens it again', (
    tester,
  ) async {
    final rig = await openMenu(tester);
    rig.web.log.clear();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(WebPageView)),
    );
    await container.read(webSessionProvider.notifier).allow('p', (
      installedAt: 1,
      host: 'x.example.com',
    ));
    await chooseClear(rig);
    await tester.tap(find.text('Clear'));
    await rig.settle();

    expect(container.read(webSessionProvider), isEmpty);
    expect(find.text('Website data cleared'), findsOneWidget);
    expect(rig.web.views, hasLength(2));
    expect(rig.web.views.first.disposed, isTrue);
    // Still the address it comes back to, not the plugin's own page.
    expect(
      find.bySemanticsLabel('Page address: ${homeUrl}a, tap to edit'),
      findsOneWidget,
    );
    rig.web.log.clear();
    rig.view.create();
    await rig.settle();
    expect(rig.web.log, contains('load ${homeUrl}a'));
  });

  testWidgets('clearing again before the page is back keeps its address', (
    tester,
  ) async {
    final rig = await openMenu(tester);
    for (var time = 0; time < 2; time++) {
      if (time > 0) await rig.tap('Options');
      await chooseClear(rig);
      await tester.tap(find.text('Clear'));
      await rig.settle();
      rig.web.log.clear();
      rig.view.create();
      await rig.settle();
      expect(rig.web.log, contains('load ${homeUrl}a'));
    }
  });

  testWidgets('data that stays is said so, and the page comes back', (
    tester,
  ) async {
    final rig = await openMenu(tester);
    rig.clearFails = true;
    await chooseClear(rig);
    await tester.tap(find.text('Clear'));
    await rig.settle();

    expect(find.text('Couldn’t clear website data'), findsOneWidget);
    expect(rig.web.views, hasLength(2));
  });

  testWidgets('the address cannot be edited while the data goes', (
    tester,
  ) async {
    final rig = await openMenu(tester);
    // The old page takes its time to leave.
    rig.web.finishesBlank = false;
    await chooseClear(rig);
    await tester.tap(find.text('Clear'));
    await tester.pump(const Duration(milliseconds: 100));

    // The pill, by its lock: the host is cut at large text.
    await tester.tap(find.byIcon(KIcons.lockClosed));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(TextField), findsNothing);
    await tester.pump(const Duration(seconds: 3));
    await rig.settle();
  });

  testWidgets('✕ still works after clearing', (tester) async {
    final rig = await openMenu(tester);
    await chooseClear(rig);
    await tester.tap(find.text('Clear'));
    await rig.settle();
    rig.view.create();
    await rig.settle();

    await tester.tap(byIconButton('Close'));
    await rig.settle();

    expect(rig.screenOpen, isFalse);
    expect(rig.view.disposed, isTrue);
  });
}
