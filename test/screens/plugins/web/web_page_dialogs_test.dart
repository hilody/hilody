import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/icon_button_finders.dart';
import 'web_page_support.dart';

void main() {
  Future<WebRig> open(WidgetTester tester, {double textScale = 1}) async {
    final rig = WebRig(tester);
    await rig.open(textScale: textScale);
    await rig.commit(homeUrl);
    return rig;
  }

  Future<JsConfirmResponse?> confirm(WebRig rig, String message) async =>
      rig.view.params.onJsConfirm!(
        rig.view.controller,
        JsConfirmRequest(url: WebUri(homeUrl), message: message),
      )!;

  testWidgets('confirm is titled with the host and answers the page', (
    tester,
  ) async {
    final rig = await open(tester);
    final answer = confirm(rig, 'Sure?');
    await rig.settle();
    expect(find.text('music.example.com'), findsWidgets);
    expect(find.text('Sure?'), findsOneWidget);
    expect(find.text('Block dialogs'), findsNothing);

    await tester.tap(find.text('Accept'));
    await rig.settle();
    expect((await answer)!.action, JsConfirmResponseAction.CONFIRM);
  });

  testWidgets('prompt returns what was typed', (tester) async {
    final rig = await open(tester, textScale: 2);
    final answer = rig.view.params.onJsPrompt!(
      rig.view.controller,
      JsPromptRequest(
        url: WebUri(homeUrl),
        message: 'Name?',
        defaultValue: 'a',
      ),
    )!;
    await rig.settle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'a',
    );
    await tester.enterText(find.byType(TextField), 'Ed');
    await tester.tap(find.text('Accept'));
    await rig.settle();

    expect((await answer)!.value, 'Ed');
    expect(tester.takeException(), isNull);
  });

  testWidgets('from the third dialog on, the user can stop them', (
    tester,
  ) async {
    final rig = await open(tester);
    for (var i = 1; i <= 2; i++) {
      final answer = confirm(rig, 'n$i');
      await rig.settle();
      expect(find.text('Block dialogs'), findsNothing);
      await tester.tap(find.text('Cancel'));
      await rig.settle();
      await answer;
    }
    final third = confirm(rig, 'n3');
    await rig.settle();
    await tester.tap(find.text('Block dialogs'));
    await rig.settle();
    expect((await third)!.action, JsConfirmResponseAction.CANCEL);

    final fourth = await confirm(rig, 'n4');
    await rig.settle();
    expect(fourth!.action, JsConfirmResponseAction.CANCEL);
    expect(find.text('n4'), findsNothing);
  });

  testWidgets('a long host and text leave the buttons on screen', (
    tester,
  ) async {
    final rig = await open(tester, textScale: 2);
    for (var i = 0; i < 2; i++) {
      final answer = confirm(rig, 'n$i');
      await rig.settle();
      await tester.tap(find.text('Cancel'));
      await rig.settle();
      await answer;
    }
    confirm(rig, 'very long sentence of the page ' * 60);
    await rig.settle();

    for (final button in ['Block dialogs', 'Cancel', 'Accept']) {
      expect(find.text(button).hitTestable(), findsOneWidget, reason: button);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a huge text is cut before it is laid out', (tester) async {
    final rig = await open(tester);
    confirm(rig, 'a' * 100000);
    await rig.settle();

    expect(find.text('${'a' * 2000}…'), findsOneWidget);
  });

  testWidgets('Back closes the dialog, not the screen', (tester) async {
    final rig = await open(tester);
    final answer = confirm(rig, 'Sure?');
    await rig.settle();

    await rig.systemBack();

    expect((await answer)!.action, JsConfirmResponseAction.CANCEL);
    expect(rig.screenOpen, isTrue);
  });

  testWidgets('a dialog does not outlive the screen', (tester) async {
    final rig = await open(tester);
    confirm(rig, 'Sure?');
    await rig.settle();

    rig.rows.add(const []);
    await rig.settle();

    expect(rig.screenOpen, isFalse);
    expect(find.text('Sure?'), findsNothing);
    expect(find.text('host page'), findsOneWidget);
  });

  testWidgets('after Cancel, downloads wait for a new page or a reload', (
    tester,
  ) async {
    final rig = await open(tester);
    Future<bool> asks() async {
      await rig.view.params.onDownloadStarting!(
        rig.view.controller,
        DownloadStartRequest(url: WebUri('${homeUrl}a.mp3'), contentLength: 1),
      );
      await rig.settle();
      return find.text('Cancel').evaluate().isNotEmpty;
    }

    Future<void> cancel() async {
      await tester.tap(find.text('Cancel'));
      await rig.settle();
    }

    expect(await asks(), isTrue);
    await cancel();
    expect(await asks(), isFalse);

    await rig.commit('${homeUrl}other');
    expect(await asks(), isTrue);
    await cancel();
    expect(await asks(), isFalse);

    await rig.menu('Reload');
    expect(await asks(), isTrue);
  });

  testWidgets('a download is offered to the browser', (tester) async {
    final rig = await open(tester);
    await rig.view.params.onDownloadStarting!(
      rig.view.controller,
      DownloadStartRequest(url: WebUri('${homeUrl}a.mp3'), contentLength: 1),
    );
    await rig.settle();

    await tester.tap(find.text('Open in browser'));
    await rig.settle();

    expect(rig.opener.opened, [Uri.parse('${homeUrl}a.mp3')]);
    expect(byIconButton('Close'), findsOneWidget);
  });
}
