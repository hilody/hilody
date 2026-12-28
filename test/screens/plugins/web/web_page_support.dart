import 'dart:async';

import 'package:hilody/src/platform/state/device_id_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/platform/domain/link_opener.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/platform/state/link_opener_provider.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/screens/plugins/web/web_page_host.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../support/memory_settings_store.dart';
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
  final shared = <Uri>[];
  var works = true;

  @override
  Future<bool> share(Uri link) async {
    shared.add(link);
    return works;
  }

  @override
  Future<bool> open(Uri link) async {
    opened.add(link);
    return works;
  }
}

/// Where the page shrinks to in a test shell; a tap opens it again.
class MinimisedPlace extends StatelessWidget {
  const MinimisedPlace({super.key});

  @override
  Widget build(BuildContext context) => KMorphTarget(
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: WebPageHost.of(context).expand,
      child: const SizedBox.square(dimension: 56),
    ),
  );
}

/// The page over a plain page under [WebPageHost], driven through the fake
/// engine.
class WebRig {
  WebRig(this.tester) : web = FakeWebViewPlatform.install() {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('hilody/web_data'),
      (call) async {
        web.log.add(call.method);
        await clearHeld?.future;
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
  late final GoRouter router;
  late final ProviderContainer container;
  var clearFails = false;

  /// Holds the removal of the website data back.
  Completer<void>? clearHeld;

  FakeWebView get view => web.views.last;

  /// What the online results route was asked to open.
  final opened = <String>[];

  /// Whether the page's view was already destroyed at that moment.
  bool? disposedWhenOpened;

  Future<void> open({
    List<Override> overrides = const [],
    double textScale = 1,
    double bottomInset = 0,
    double width = 360,
    bool createView = true,
    bool canMinimise = false,
    ValueChanged<WebPageItem?>? onChanged,
  }) async {
    tester.view.physicalSize = Size(width, 800);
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
        deviceIdProvider.overrideWithValue('test-device'),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);
    // Not awaited: a close waited on in a tear-down never completes.
    addTearDown(() => unawaited(rows.close()));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: _app(textScale, canMinimise, onChanged),
      ),
    );
    await tester.tap(find.text('host page'));
    await settle();
    if (!createView) return;
    view.create();
    await settle();
  }

  Widget _app(
    double textScale,
    bool canMinimise,
    ValueChanged<WebPageItem?>? onChanged,
  ) {
    final theme = buildHilodyTheme(brightness: Brightness.light);
    Widget scale(BuildContext context, Widget? child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    );
    final host = Scaffold(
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
    );
    final router = this.router = GoRouter(
      routes: [
        ShellRoute(
          builder: (_, _, child) => WebPageHost(
            canMinimise: canMinimise,
            onChanged: onChanged,
            child: canMinimise
                ? Column(
                    children: [
                      Expanded(child: child),
                      const MinimisedPlace(),
                    ],
                  )
                : child,
          ),
          routes: [
            GoRoute(path: '/', builder: (_, _) => host),
            GoRoute(
              path: '/other',
              builder: (_, _) => const Scaffold(body: Text('other page')),
            ),
            GoRoute(
              path: '/online/search/:id/results',
              builder: (_, state) {
                opened.add(
                  '${state.pathParameters['id']} '
                  '${state.uri.queryParameters['q']}',
                );
                disposedWhenOpened ??= view.disposed;
                return const Scaffold(body: Text('results'));
              },
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    return MaterialApp.router(
      theme: theme,
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: scale,
      routerConfig: router,
    );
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

  /// Chooses a row of the ⋮ menu.
  Future<void> menu(String row) async {
    await tap('Options');
    await tester.ensureVisible(find.text(row));
    await settle();
    await tester.tap(find.text(row));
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

  /// Whether the page is still in the tree, offstage included.
  bool get screenOpen =>
      find.byType(WebPageView, skipOffstage: false).evaluate().isNotEmpty;
}
