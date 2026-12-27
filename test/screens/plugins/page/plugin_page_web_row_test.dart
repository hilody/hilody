import 'package:flutter/widgets.dart' show Size, Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/state/web_view_provider.dart';
import 'package:hilody/src/plugins/state/web_session_provider.dart';
import 'package:hilody/src/screens/plugins/web/web_page_host.dart';
import 'package:hilody_ui/hilody_ui.dart' show KFont, KSwitch;

import '../../../support/fake_web_view.dart';
import '../../../plugins/domain/chat_test_support.dart' show chatManifest;
import '../../../plugins/domain/plugin_test_support.dart';
import '../support/page_fixtures.dart';
import '../support/plugin_fixtures.dart';

const _url = 'https://music.example.com';

Future<void> _pump(
  WidgetTester tester, {
  required bool supported,
  String? webPage = _url,
  Map<String, Object?>? json,
}) async {
  await pumpPlugins(
    tester,
    // The web page closes itself when its plugin is not in the installed list.
    StoreFixture(live: [liveRow('id-demo')]),
    location: pagePath,
    size: const Size(400, 2400),
    textScale: 2,
    // The page opens under the host, which the app shell holds.
    shellWrap: (child) => WebPageHost(child: child),
    overrides: [
      ...pageOverrides(
        AsyncData(
          pageData(
            manifest: parseOk(
              json ??
                  withMeta((m) {
                    if (webPage != null) m['webPage'] = webPage;
                  }),
            ),
          ),
        ),
      ),
      webViewSupportedProvider.overrideWithValue(supported),
    ],
  );
}

void main() {
  testWidgets('the address is in the app monospace', (tester) async {
    await _pump(tester, supported: true);
    expect(tester.widget<Text>(find.text(_url)).style!.fontFamily, KFont.mono);
  });

  testWidgets('the row shows the address and opens the page', (tester) async {
    FakeWebViewPlatform.install();
    await _pump(tester, supported: true);
    expect(find.text(_url), findsOneWidget);

    await tester.ensureVisible(find.text('Open in app'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open in app'));
    await tester.pumpAndSettle();

    expect(find.byType(WebPageView), findsOneWidget);
  });

  testWidgets('no row without a web page', (tester) async {
    await _pump(tester, supported: true, webPage: null);
    expect(find.text('Open in app'), findsNothing);
  });

  testWidgets('no row where there is no WebView', (tester) async {
    await _pump(tester, supported: false);
    expect(find.text('Open in app'), findsNothing);
  });

  testWidgets('the sign-in switch writes what the user chose', (tester) async {
    await _pump(tester, supported: true);
    const title = 'Use the signed-in account';
    expect(find.text('Uses the cookies of music.example.com'), findsOneWidget);
    KSwitch knob() => tester.widget<KSwitch>(find.byType(KSwitch));
    expect(knob().value, isFalse);
    final grants = ProviderScope.containerOf(tester.element(find.text(title)));

    await tester.ensureVisible(find.text(title));
    await tester.pumpAndSettle();
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
    expect(knob().value, isTrue);
    expect(
      grants.read(webSessionProvider).values.single.host,
      'music.example.com',
    );

    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
    expect(knob().value, isFalse);
    expect(grants.read(webSessionProvider), isEmpty);
  });

  testWidgets('no sign-in switch without a site', (tester) async {
    await _pump(tester, supported: true, webPage: null);
    expect(find.text('Use the signed-in account'), findsNothing);
  });

  testWidgets('no sign-in switch where there is no WebView', (tester) async {
    await _pump(tester, supported: false);
    expect(find.text('Use the signed-in account'), findsNothing);
  });

  for (final (type, json) in [
    ('ai-translate', aiManifest()),
    ('ai-chat', chatManifest()),
  ]) {
    testWidgets('$type: open in app, but no sign-in switch', (tester) async {
      (json['metadata']! as Map<String, Object?>)['webPage'] = _url;
      await _pump(tester, supported: true, json: json);
      expect(find.text('Open in app'), findsOneWidget);
      expect(find.text('Use the signed-in account'), findsNothing);
    });
  }
}
