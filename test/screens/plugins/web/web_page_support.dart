import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/platform/domain/link_opener.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/platform/state/link_opener_provider.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/screens/plugins/web/web_page_screen.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../support/fake_web_view.dart';
import '../../../support/icon_button_finders.dart';
import '../support/page_fixtures.dart';

const homeUrl = 'https://music.example.com/';

class FakeNetwork implements NetworkCost {
  FakeNetwork(this.current);

  @override
  NetworkCostLevel current;

  @override
  Stream<NetworkCostLevel> get changes => const Stream.empty();

  @override
  Future<void> dispose() async {}
}

class FakeOpener implements LinkOpener {
  final opened = <Uri>[];
  var works = true;

  @override
  Future<bool> open(Uri link) async {
    opened.add(link);
    return works;
  }
}

/// The page screen over a plain host page, driven through the fake engine.
class WebRig {
  WebRig(this.tester) : web = FakeWebViewPlatform.install() {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('hilody/web_data'),
      (call) async {
        web.log.add(call.method);
        if (clearFails) throw PlatformException(code: 'failed');
        return true;
      },
    );
  }

  final WidgetTester tester;
  final FakeWebViewPlatform web;
  final network = FakeNetwork(NetworkCostLevel.unmetered);
  final opener = FakeOpener();
  final rows = StreamController<List<PluginRow>>.broadcast();
  late final ProviderContainer container;
  var clearFails = false;

  FakeWebView get view => web.views.last;

  Future<void> open({
    List<Override> overrides = const [],
    double textScale = 1,
    double bottomInset = 0,
    bool createView = true,
  }) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.viewPadding = FakeViewPadding(bottom: bottomInset);
    tester.view.padding = FakeViewPadding(bottom: bottomInset);
    addTearDown(tester.view.reset);
    container = ProviderContainer(
      overrides: [
        installedPluginsProvider.overrideWith((ref) async* {
          yield [pageRow()];
          yield* rows.stream;
        }),
        networkCostProvider.overrideWithValue(network),
        linkOpenerProvider.overrideWithValue(opener),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);
    // Not awaited: a close waited on in a tear-down never completes.
    addTearDown(() => unawaited(rows.close()));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => unawaited(
                  openPluginWebPage(
                    context,
                    installId: 'id-demo',
                    url: Uri.parse(homeUrl),
                  ),
                ),
                child: const Text('host page'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('host page'));
    await settle();
    if (!createView) return;
    view.create();
    await settle();
  }

  /// Without a WebView on the device no view is ever made.
  Future<void> openWithoutView() => open(createView: false);

  /// Not pumpAndSettle: a loading bar or a toast must not hold a test up.
  Future<void> settle() async {
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// The engine shows [url]: started, drawn, finished.
  Future<void> commit(String url, {bool back = false}) async {
    view.controller.back = back;
    final address = WebUri(url);
    view.params.onLoadStart!(view.controller, address);
    view.params.onPageCommitVisible!(view.controller, address);
    view.params.onLoadStop!(view.controller, address);
    await settle();
  }

  Future<void> fail(String url, WebResourceErrorType type) async {
    view.params.onReceivedError!(
      view.controller,
      WebResourceRequest(url: WebUri(url), isForMainFrame: true),
      WebResourceError(description: '', type: type),
    );
    await settle();
  }

  Future<void> systemBack() async {
    await tester.binding.handlePopRoute();
    await settle();
  }

  Future<void> tap(String tooltip) async {
    await tester.tap(byIconButton(tooltip));
    await settle();
  }

  bool get screenOpen => find.byType(PluginWebPageScreen).evaluate().isNotEmpty;
}
