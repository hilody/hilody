import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../support/icon_button_finders.dart';
import 'web_page_support.dart';

const _bottomBars = [0.0, 24.0, 48.0];

void main() {
  testWidgets('✕ closes the page before the screen goes', (tester) async {
    final rig = WebRig(tester);
    await rig.open();
    await rig.commit(homeUrl);
    rig.web.log.clear();

    await rig.tap('Close');

    expect(rig.screenOpen, isFalse);
    expect(rig.web.log, containsAllInOrder(['load about:blank', 'dispose']));
  });

  testWidgets('a second ✕ while closing does nothing', (tester) async {
    final rig = WebRig(tester);
    await rig.open();
    await rig.commit(homeUrl);
    rig.web.finishesBlank = false;
    rig.web.log.clear();

    await tester.tap(byIconButton('Close'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(rig.screenOpen, isTrue);
    // Shown as going, and no other way out starts a second leave.
    expect(tester.widget<KIconButton>(byIconButton('Close')).busy, isTrue);
    await tester.tap(byIconButton('Close'), warnIfMissed: false);
    await tester.binding.handlePopRoute();
    rig.rows.add(const []);
    await tester.pump(const Duration(seconds: 3));
    await rig.settle();

    expect(rig.screenOpen, isFalse);
    expect(rig.web.log.where((e) => e == 'load about:blank'), hasLength(1));
    expect(find.text('host page'), findsOneWidget);
  });

  testWidgets('Back stops editing, then goes back a page, then closes', (
    tester,
  ) async {
    final rig = WebRig(tester);
    await rig.open();
    await rig.commit('${homeUrl}album', back: true);
    await tester.tap(find.textContaining('example.com'));
    await rig.settle();
    expect(find.byType(TextField), findsOneWidget);
    rig.web.log.clear();

    await rig.systemBack();
    expect(find.byType(TextField), findsNothing);
    expect(rig.web.log, isNot(contains('goBack')));

    await rig.systemBack();
    expect(rig.web.log, contains('goBack'));
    expect(rig.screenOpen, isTrue);

    await rig.commit(homeUrl);
    await rig.systemBack();
    expect(rig.screenOpen, isFalse);
    expect(rig.web.log, contains('dispose'));
  });

  testWidgets('a dead render process closes the screen and says so', (
    tester,
  ) async {
    final rig = WebRig(tester);
    await rig.open();
    await rig.commit(homeUrl);

    rig.view.params.onRenderProcessGone!(
      rig.view.controller,
      RenderProcessGoneDetail(didCrash: true),
    );
    await rig.settle();

    expect(rig.screenOpen, isFalse);
    expect(
      find.text('The web page hit an error and was closed'),
      findsOneWidget,
    );
  });

  testWidgets('a removed plugin closes its page', (tester) async {
    final rig = WebRig(tester);
    await rig.open();
    await rig.commit(homeUrl);

    rig.rows.add(const []);
    await rig.settle();

    expect(rig.screenOpen, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the address shows the host; editing shows the whole address', (
    tester,
  ) async {
    final rig = WebRig(tester);
    await rig.open();
    await rig.commit('${homeUrl}a?q=1');
    expect(find.textContaining('example.com'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        'Page address: https://music.example.com/a?q=1, tap to edit',
      ),
      findsOneWidget,
    );

    await tester.tap(find.textContaining('example.com'));
    await rig.settle();
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, '${homeUrl}a?q=1');
    // Selected towards the start, which is what a long address shows.
    expect(field.controller!.selection.start, 0);
    expect(field.controller!.selection.extentOffset, 0);
    expect(field.controller!.selection.end, '${homeUrl}a?q=1'.length);
    // The pill is the only border.
    final decoration = tester
        .widget<InputDecorator>(find.byType(InputDecorator))
        .decoration;
    expect(decoration.focusedBorder, InputBorder.none);
    expect(decoration.enabledBorder, InputBorder.none);
    // The page moving on keeps what is in the field.
    await rig.commit('${homeUrl}b');
    expect(field.controller!.text, '${homeUrl}a?q=1');
  });

  testWidgets('Esc while composing keeps the address field', (tester) async {
    final rig = WebRig(tester);
    await rig.open();
    await rig.commit(homeUrl);
    await tester.tap(find.textContaining('example.com'));
    await rig.settle();
    await tester.showKeyboard(find.byType(TextField));
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'xin',
        selection: TextSelection.collapsed(offset: 3),
        composing: TextRange(start: 0, end: 3),
      ),
    );
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await rig.settle();
    expect(find.byType(TextField), findsOneWidget);
  });

  for (final (typed, toast) in [
    ('not an address', 'Not a valid address'),
    ('http://music.example.com', 'Hilody opens https pages only'),
  ]) {
    testWidgets('“$typed” is refused: $toast', (tester) async {
      final rig = WebRig(tester);
      await rig.open();
      await rig.commit(homeUrl);
      await tester.tap(find.textContaining('example.com'));
      await rig.settle();
      rig.web.log.clear();

      await tester.enterText(find.byType(TextField), typed);
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await rig.settle();

      expect(find.text(toast), findsOneWidget);
      expect(rig.web.log.where((e) => e.startsWith('load ')), isEmpty);
    });
  }

  testWidgets('an address typed after the first page failed is shown', (
    tester,
  ) async {
    final rig = WebRig(tester);
    await rig.open();
    await rig.fail(homeUrl, WebResourceErrorType.HOST_LOOKUP);
    await tester.tap(find.byIcon(KIcons.lockClosed));
    await rig.settle();
    await tester.enterText(find.byType(TextField), 'https://other.test/x');
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await rig.settle();
    expect(find.text('other.test'), findsOneWidget);
  });

  testWidgets('a typed address with a port is loaded', (tester) async {
    final rig = WebRig(tester);
    await rig.open();
    await rig.commit(homeUrl);
    await tester.tap(find.textContaining('example.com'));
    await rig.settle();

    await tester.enterText(find.byType(TextField), 'nas.vn:8443');
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await rig.settle();

    expect(rig.web.log, contains('load https://nas.vn:8443'));
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('the address pill is drawn 40 high and tapped 48 high', (
    tester,
  ) async {
    final rig = WebRig(tester);
    await rig.open();
    await rig.commit(homeUrl);
    final pill = tester.getRect(
      find.ancestor(
        of: find.textContaining('example.com'),
        matching: find.byType(InkWell),
      ),
    );
    expect(pill.height, 40);

    await tester.tapAt(pill.topCenter - const Offset(0, 3));
    await rig.settle();

    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('a port of its own is shown with the host', (tester) async {
    final rig = WebRig(tester);
    await rig.open();
    await rig.commit('https://nas.vn:8443/');
    expect(find.text('nas.vn:8443'), findsOneWidget);

    final answer = rig.view.params.onJsAlert!(
      rig.view.controller,
      JsAlertRequest(url: WebUri('https://nas.vn:8443/'), message: 'hi'),
    )!;
    await rig.settle();
    expect(find.text('nas.vn:8443'), findsNWidgets(2));
    await tester.tap(find.text('Close').last);
    await rig.settle();
    await answer;

    await rig.fail('https://nas.vn:8443/x', WebResourceErrorType.HOST_LOOKUP);
    expect(find.textContaining('nas.vn:8443 is not answering'), findsOneWidget);

    final long = '${'very-long-subdomain.' * 5}example.com:8443';
    await rig.commit('https://$long/');
    final shown = tester.widget<Text>(find.textContaining(':8443')).data!;
    expect(shown, startsWith('…'));
    expect(shown, endsWith('.com:8443'));
  });

  testWidgets('a long host is cut at its start', (tester) async {
    final rig = WebRig(tester);
    await rig.open();
    final host = '${'very-long-subdomain.' * 5}example.com';
    await rig.commit('https://$host/');

    final shown = tester.widget<Text>(find.textContaining('example.com')).data!;
    expect(shown, startsWith('…'));
    expect(shown, endsWith('example.com'));
  });

  testWidgets('⟳ is ■ while loading', (tester) async {
    final rig = WebRig(tester);
    await rig.open();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    rig.web.log.clear();

    await rig.tap('Stop loading');
    expect(rig.web.log, contains('stopLoading'));
    expect(find.byType(LinearProgressIndicator), findsNothing);

    await rig.commit(homeUrl);
    rig.web.log.clear();
    await rig.tap('Reload');
    expect(rig.web.log, contains('reload'));
  });

  testWidgets('a load that failed offers retry and the browser', (
    tester,
  ) async {
    final rig = WebRig(tester);
    await rig.open();
    await rig.fail(homeUrl, WebResourceErrorType.HOST_LOOKUP);

    expect(find.text('Can’t open the page'), findsOneWidget);
    expect(
      find.textContaining('music.example.com is not answering'),
      findsOneWidget,
    );
    await tester.tap(find.text('Open in browser'));
    await rig.settle();
    expect(rig.opener.opened, [Uri.parse(homeUrl)]);
    await tester.tap(find.text('Try again'));
    await rig.settle();
    expect(find.text('Can’t open the page'), findsNothing);
  });

  testWidgets('without a network the page says so', (tester) async {
    final rig = WebRig(tester);
    rig.network.current = NetworkCostLevel.offline;
    await rig.open();
    await rig.fail(homeUrl, WebResourceErrorType.HOST_LOOKUP);

    expect(find.text('No network.'), findsOneWidget);
    expect(find.text('Open in browser'), findsOneWidget);
  });

  Finder cover() => find.byWidgetPredicate(
    (w) => w is ColoredBox && w.color == Colors.white && w.child == null,
  );

  testWidgets('■ on a retry brings the error page back', (tester) async {
    final rig = WebRig(tester);
    await rig.open();
    await rig.fail(homeUrl, WebResourceErrorType.HOST_LOOKUP);
    await rig.commit(homeUrl);
    await tester.tap(find.text('Try again'));
    await rig.settle();
    // The page ground and the cover over the engine's error page.
    expect(cover(), findsNWidgets(2));

    await rig.tap('Stop loading');

    expect(find.text('Can’t open the page'), findsOneWidget);
  });

  testWidgets('■ on a retry brings the unsafe lock back', (tester) async {
    final rig = WebRig(tester);
    await rig.open();
    await rig.fail(homeUrl, WebResourceErrorType.SERVER_CERTIFICATE_UNTRUSTED);
    // Once on the error view.
    expect(find.byIcon(KIcons.insecure), findsNWidgets(2));
    expect(find.byIcon(KIcons.lockClosed), findsNothing);
    await tester.tap(find.text('Try again'));
    await rig.settle();

    await rig.tap('Stop loading');

    expect(find.text('Connection is not secure'), findsOneWidget);
    expect(find.byIcon(KIcons.insecure), findsNWidgets(2));
  });

  testWidgets('the cover goes when the new page is drawn, still loading', (
    tester,
  ) async {
    final rig = WebRig(tester);
    await rig.open();
    await rig.fail(homeUrl, WebResourceErrorType.HOST_LOOKUP);
    await rig.commit(homeUrl);
    await tester.tap(find.text('Try again'));
    await rig.settle();
    final view = rig.view;

    view.params.onLoadStart!(view.controller, WebUri(homeUrl));
    view.params.onPageCommitVisible!(view.controller, WebUri(homeUrl));
    await rig.settle();

    expect(cover(), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });

  testWidgets('Back from an error page stays covered until the page', (
    tester,
  ) async {
    final rig = WebRig(tester);
    await rig.open();
    await rig.commit(homeUrl);
    await rig.fail('${homeUrl}x', WebResourceErrorType.HOST_LOOKUP);
    await rig.commit('${homeUrl}x', back: true);

    await rig.tap('Back');
    expect(rig.web.log, contains('goBack'));
    expect(cover(), findsNWidgets(2));

    await rig.commit(homeUrl);
    expect(cover(), findsOneWidget);
  });

  testWidgets('a bad certificate offers no way past it', (tester) async {
    final rig = WebRig(tester);
    await rig.open();
    await rig.commit(homeUrl);
    expect(find.byIcon(KIcons.lockClosed), findsOneWidget);
    await rig.fail(homeUrl, WebResourceErrorType.SERVER_CERTIFICATE_UNTRUSTED);

    // The address bar and the error view.
    expect(find.byIcon(KIcons.insecure), findsNWidgets(2));
    expect(find.byIcon(KIcons.lockClosed), findsNothing);
    expect(find.text('Connection is not secure'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Open in browser'), findsNothing);
  });

  testWidgets('a device without a WebView says so', (tester) async {
    final rig = WebRig(tester);
    rig.web.hasWebView = false;
    await rig.openWithoutView();

    expect(find.textContaining('Android System WebView'), findsOneWidget);
    await rig.tap('Close');
    expect(rig.screenOpen, isFalse);
  });

  testWidgets('the address is shown before the page arrives', (tester) async {
    final rig = WebRig(tester);
    await rig.open();

    expect(find.textContaining('example.com'), findsOneWidget);
    expect(byIconButton('Hilody cannot open this page'), findsOneWidget);
  });

  testWidgets('a bad certificate of another host changes nothing', (
    tester,
  ) async {
    final rig = WebRig(tester);
    await rig.open();
    await rig.commit(homeUrl);
    await rig.view.params.onReceivedServerTrustAuthRequest!(
      rig.view.controller,
      ServerTrustChallenge(
        protectionSpace: URLProtectionSpace(host: 'pictures.test'),
      ),
    );
    await rig.settle();

    expect(find.text('Connection is not secure'), findsNothing);
  });

  testWidgets('Retry asks the device for a WebView again', (tester) async {
    final rig = WebRig(tester);
    rig.web.hasWebView = false;
    await rig.openWithoutView();

    rig.web.hasWebView = true;
    await tester.tap(find.text('Try again'));
    await rig.settle();

    expect(rig.web.views, hasLength(1));
    expect(find.textContaining('Android System WebView'), findsNothing);
  });

  testWidgets('■ and a blocked intent link show no error page', (tester) async {
    final rig = WebRig(tester);
    await rig.open();
    await rig.commit(homeUrl);
    await rig.fail(homeUrl, WebResourceErrorType.CANCELLED);
    await rig.fail('intent://x', WebResourceErrorType.UNKNOWN);

    expect(find.text('Can’t open the page'), findsNothing);
  });

  for (final bar in _bottomBars) {
    testWidgets('the footer stays above a ${bar.round()} dp system bar', (
      tester,
    ) async {
      final rig = WebRig(tester);
      await rig.open(bottomInset: bar, textScale: 2);
      await rig.commit(homeUrl);

      expect(
        tester.getRect(byIconButton('Back')).bottom,
        lessThanOrEqualTo(800 - bar),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the footer and the lock are spaced as drawn', (tester) async {
    final rig = WebRig(tester);
    await rig.open();
    await rig.commit(homeUrl);
    Rect button(String name) => tester.getRect(byIconButton(name));

    expect(button('Back').left, 4);
    expect(button('Home · Coming soon').left - button('Back').right, 4);
    expect(button('Options').right, 356);
    final lock = tester.getRect(find.byIcon(KIcons.lockClosed));
    expect(lock.width, 16);
    expect(
      tester.getRect(find.textContaining('example.com')).left - lock.right,
      6,
    );
  });

  testWidgets('every icon button has a name', (tester) async {
    final rig = WebRig(tester);
    await rig.open();
    await rig.commit(homeUrl);

    for (final name in [
      'Close',
      'Reload',
      'Back',
      'Home · Coming soon',
      'Hilody cannot open this page',
      'Options',
    ]) {
      expect(byIconButton(name), findsOneWidget, reason: name);
    }
  });
}
