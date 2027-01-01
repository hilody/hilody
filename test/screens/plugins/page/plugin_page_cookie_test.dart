import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/domain/web_cookies.dart';
import 'package:hilody/src/platform/state/web_view_provider.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart'
    show WebUri;
import 'package:hilody/src/plugins/state/web_session_provider.dart';
import 'package:hilody/src/screens/plugins/web/web_page_host.dart';

import '../../../plugins/domain/plugin_test_support.dart';
import '../../../support/fake_web_cookie_store.dart';
import '../../../support/fake_web_view.dart';
import '../../../support/icon_button_finders.dart';
import '../support/page_fixtures.dart';
import '../support/plugin_fixtures.dart';
import '../web/web_page_support.dart' show MinimisedPlace;

const _secret = 'sEcReT-value';
const _host = 'music.example.com';

Future<FakeWebCookieStore> _pump(
  WidgetTester tester, {
  bool supported = true,
  bool webPage = true,
  List<WebCookie> cookies = const [
    WebCookie('SID', _secret, domain: '.example.com', path: '/'),
    WebCookie('b', '2', path: '/'),
  ],
  double textScale = 1,
}) async {
  final store = FakeWebCookieStore(cookies);
  await pumpPlugins(
    tester,
    StoreFixture(live: [liveRow('id-demo')]),
    location: pagePath,
    size: const Size(400, 4000),
    textScale: textScale,
    shellWrap: (child) => WebPageHost(
      canMinimise: true,
      child: Column(
        children: [
          Expanded(child: child),
          const MinimisedPlace(),
        ],
      ),
    ),
    overrides: [
      ...pageOverrides(
        AsyncData(
          pageData(
            manifest: parseOk(
              withMeta((m) {
                if (webPage) m['webPage'] = 'https://$_host';
              }),
            ),
          ),
        ),
      ),
      webViewSupportedProvider.overrideWithValue(supported),
      webCookieStoreProvider.overrideWithValue(store),
    ],
  );
  await tester.pumpAndSettle();
  return store;
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Cookie'));
  await tester.pumpAndSettle();
  await _tap(tester, 'Cookie');
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pumpAndSettle();
}

bool _enabled(WidgetTester tester, Type type, String label) =>
    tester.widget<ButtonStyleButton>(find.widgetWithText(type, label)).enabled;

/// Opens the plugin's web page and lets it load.
Future<FakeWebView> _openPage(
  WidgetTester tester,
  FakeWebViewPlatform web,
) async {
  // Not pumpAndSettle before the page has loaded: its bar keeps moving.
  await tester.tap(find.text('Open in app'));
  for (var frame = 0; frame < 12; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  final view = web.views.single..create();
  final url = WebUri('https://$_host');
  view.params.onLoadStart!(view.controller, url);
  view.params.onPageCommitVisible!(view.controller, url);
  view.params.onLoadStop!(view.controller, url);
  await tester.pumpAndSettle();
  return view;
}

void main() {
  testWidgets('the row counts the cookies and never shows a value', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester);
    expect(find.text('$_host · 2 cookies'), findsOneWidget);
    expect(find.textContaining(_secret), findsNothing);
    expect(find.bySemanticsLabel(RegExp(_secret)), findsNothing);
    semantics.dispose();
  });

  testWidgets('no row without a web page or a WebView', (tester) async {
    await _pump(tester, supported: false);
    expect(find.text('Cookie'), findsNothing);
  });

  testWidgets('no row for a plugin without a site', (tester) async {
    await _pump(tester, webPage: false);
    expect(find.text('Cookie'), findsNothing);
  });

  testWidgets('the box holds one text and Save writes the changes', (
    tester,
  ) async {
    final store = await _pump(tester);
    await _open(tester);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, 'SID=$_secret; b=2');
    expect(field.decoration!.labelText, _host);
    expect(field.minLines, 6);
    // The keyboard must neither rewrite nor learn a cookie.
    expect(field.autocorrect, isFalse);
    expect(field.enableSuggestions, isFalse);
    expect(field.enableIMEPersonalizedLearning, isFalse);
    expect(field.autofillHints, isNull);

    await _type(tester, 'SID=$_secret; c=3');
    await _tap(tester, 'Save');

    expect(find.byType(TextField), findsNothing);
    expect([for (final c in store.writes) c.name], ['c']);
    expect({for (final c in store.deletes) c.name}, {'b'});
    expect(find.text('$_host · 2 cookies'), findsOneWidget);
  });

  testWidgets('saved cookies open a new cache space', (tester) async {
    await _pump(tester);
    await _open(tester);
    final before = WebSessionNotifier.revocations;
    await _type(tester, 'SID=other-account');
    expect(WebSessionNotifier.revocations, before);
    await _tap(tester, 'Save');
    expect(WebSessionNotifier.revocations, greaterThan(before));
  });

  testWidgets('a second tap while the cookies are read opens one box', (
    tester,
  ) async {
    final store = await _pump(tester);
    await tester.ensureVisible(find.text('Cookie'));
    await tester.pumpAndSettle();
    final read = Completer<void>();
    store.hold = read.future;
    await tester.tap(find.text('Cookie'));
    await tester.tap(find.text('Cookie'));
    read.complete();
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('a part that is not name=value writes nothing', (tester) async {
    final store = await _pump(tester);
    await _open(tester);
    await _type(tester, 'no-equals-sign');
    expect(find.text('Use name=value, separated by ;'), findsOneWidget);
    expect(_enabled(tester, FilledButton, 'Save'), isFalse);
    expect(store.writes, isEmpty);
  });

  testWidgets('an emptied box asks before it clears the site', (tester) async {
    final store = await _pump(tester);
    await _open(tester);
    await _type(tester, '');
    await _tap(tester, 'Save');
    expect(find.text('Clear all cookies?'), findsOneWidget);
    expect(find.text('You may be signed out of $_host.'), findsOneWidget);
    await _tap(tester, 'Cancel');
    expect(store.deletes, isEmpty);
    expect(store.clearedStorage, isEmpty);
  });

  testWidgets('Clear all removes cookies and site storage', (tester) async {
    final store = await _pump(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.text('Cookie')),
    );
    final grants = container.read(webSessionProvider.notifier);
    await grants.allow('id-demo', (installedAt: 1, host: _host));
    // Android clears the whole registrable domain, so its other hosts go too.
    await grants.allow('same-site', (installedAt: 1, host: 'www.example.com'));
    await grants.allow('other-site', (installedAt: 1, host: 'x.example.org'));
    await _open(tester);
    await _tap(tester, 'Clear all');
    await _tap(tester, 'Clear');
    expect(container.read(webSessionProvider).keys, ['other-site']);
    expect(store.cookies, isEmpty);
    expect(store.clearedStorage, [Uri.parse('https://$_host')]);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('$_host · None yet'), findsOneWidget);
  });

  testWidgets('a sign-in on the minimised page is counted, and clearing it '
      'closes the page first', (tester) async {
    final web = FakeWebViewPlatform.install();
    final store = await _pump(tester, cookies: const []);
    expect(find.text('$_host · None yet'), findsOneWidget);

    final view = await _openPage(tester, web);
    store.cookies.add(const WebCookie('SID', _secret, path: '/'));
    await tester.tap(byIconButton('Options'));
    await tester.pumpAndSettle();
    await _tap(tester, 'Minimise');
    expect(view.disposed, isFalse);
    expect(find.text('$_host · 1 cookie'), findsOneWidget);

    bool? closedFirst;
    store.onClearSite = () => closedFirst = view.disposed;
    await _open(tester);
    await _tap(tester, 'Clear all');
    await _tap(tester, 'Clear');
    expect(closedFirst, isTrue);
    expect(store.cookies, isEmpty);
    expect(find.text('$_host · None yet'), findsOneWidget);
  });

  testWidgets('a sign-in is counted once the page is closed', (tester) async {
    final web = FakeWebViewPlatform.install();
    final store = await _pump(tester, cookies: const []);
    await _openPage(tester, web);
    store.cookies.add(const WebCookie('SID', _secret, path: '/'));
    await tester.tap(byIconButton('Close'));
    await tester.pumpAndSettle();
    expect(web.views.single.disposed, isTrue);
    expect(find.text('$_host · 1 cookie'), findsOneWidget);
  });

  testWidgets('with no cookie nothing to save, but the site can be cleared', (
    tester,
  ) async {
    final store = await _pump(tester, cookies: const []);
    await _open(tester);
    expect(_enabled(tester, FilledButton, 'Save'), isFalse);
    await _tap(tester, 'Clear all');
    await _tap(tester, 'Clear');
    expect(store.clearedStorage, [Uri.parse('https://$_host')]);
  });

  testWidgets('what the system kept is reported, without the values', (
    tester,
  ) async {
    final logs = <String>[];
    final sub = Logger.root.onRecord.listen(
      (r) => logs.add('${r.message} ${r.error}'),
    );
    addTearDown(sub.cancel);
    final store = await _pump(tester);
    store.deleteFails = true;
    await _open(tester);
    await _type(tester, 'b=2');
    await _tap(tester, 'Save');
    expect(find.text("Couldn't change every cookie"), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);

    store.throwsValue = true;
    await _type(tester, 'b=3');
    await _tap(tester, 'Save');
    expect(find.text("Couldn't change every cookie"), findsOneWidget);
    expect(logs, contains(startsWith('changing cookies failed')));
    expect(logs.join(), isNot(contains(_secret)));
  });

  testWidgets('the old text saved after a failure is written back', (
    tester,
  ) async {
    final store = await _pump(tester);
    store.deleteFails = true;
    await _open(tester);
    await _type(tester, 'b=3');
    await _tap(tester, 'Save');
    expect([for (final c in store.cookies) c.value], [_secret, '3']);

    await _type(tester, 'SID=$_secret; b=2');
    await _tap(tester, 'Save');
    expect(find.byType(TextField), findsNothing);
    expect([for (final c in store.cookies) c.value], [_secret, '2']);
  });

  testWidgets('Save after a clear that failed writes the cookies back', (
    tester,
  ) async {
    final store = await _pump(tester);
    store.clearsSite = false;
    final container = ProviderScope.containerOf(
      tester.element(find.text('Cookie')),
    );
    await container.read(webSessionProvider.notifier).allow('id-demo', (
      installedAt: 1,
      host: _host,
    ));
    await _open(tester);
    await _tap(tester, 'Clear all');
    await _tap(tester, 'Clear');
    expect(store.cookies, isEmpty);
    expect(find.text("Couldn't change every cookie"), findsOneWidget);
    // Off although the clear failed.
    expect(container.read(webSessionProvider), isEmpty);

    await _tap(tester, 'Save');
    expect(find.byType(TextField), findsNothing);
    expect([for (final c in store.cookies) c.value], [_secret, '2']);
  });

  testWidgets('a failed read says so and opens no box', (tester) async {
    final store = await _pump(tester);
    await tester.ensureVisible(find.text('Cookie'));
    await tester.pumpAndSettle();
    final read = Completer<void>();
    store.hold = read.future;
    await tester.tap(find.text('Cookie'));
    read.completeError(StateError('no jar'));
    await tester.pumpAndSettle();
    expect(find.text("Couldn't read the cookies"), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('the three buttons fit at twice the text size', (tester) async {
    await _pump(tester, textScale: 2);
    await _open(tester);
    expect(tester.takeException(), isNull);
  });
}
