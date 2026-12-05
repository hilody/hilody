import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/online/domain/contract/online_capabilities.dart';
import 'package:kanaru/src/online/state/browse/source_page_controller.dart';
import 'package:kanaru/src/online/state/browse/source_page_state.dart';
import 'package:kanaru/src/online/state/online_data_providers.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/online/ui/source/source_page.dart';
import 'package:kanaru/src/online/ui/states/online_clock.dart';
import 'package:kanaru/src/online/ui/states/online_plugin_links.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'source_page_support.dart';

/// A source page whose selection follows `select`, recording what the shell
/// asks of it. Loading a tab is not simulated.
class ShellPage extends SourcePageController {
  ShellPage(this.initial) : super(pageKey);

  final SourcePageState initial;
  final selects = <int>[];
  int retries = 0;
  int refreshes = 0;

  @override
  SourcePageState build() => initial;

  @override
  void select(int i) {
    selects.add(i);
    final s = state;
    if (s is SourcePageReady) state = s.withSelected(i);
  }

  @override
  void retry([int? tab]) => retries++;

  @override
  Future<void> refresh() async => refreshes++;

  void emit(SourcePageState next) => state = next;
}

/// [n] tabs, each with a loaded flat list; tab [selected] shown.
SourcePageReady tabsPage(int n, {int selected = 0, int rows = 3}) =>
    SourcePageReady(
      tabs: [
        for (var i = 0; i < n; i++)
          TabEntry(
            title: 'Tab $i',
            state: loadedFlat([
              for (var j = 0; j < rows; j++)
                song('T$i-$j', 'Blinding Lights T$i', artist: 'The Weeknd $j'),
            ]),
          ),
      ],
      selected: selected,
      singlePage: false,
    );

class ShellHandle {
  ShellHandle(this.page, this.router);

  final ShellPage page;
  final GoRouter router;
}

/// Pumps a [SourcePage] driven by a [ShellPage].
Future<ShellHandle> pumpSource(
  WidgetTester tester,
  SourcePageState initial, {
  double width = 412,
  double height = 800,
  double textScale = 1,
  Brightness brightness = Brightness.light,
  bool disableAnimations = false,
  DateTime Function()? clock,
  List<Override> overrides = const [],
  OnlineCapabilities capabilities = const OnlineCapabilities(),
  Widget? outside,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final page = ShellPage(initial);
  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      sourcePageProvider(pageKey).overrideWith(() => page),
      onlineCapabilitiesProvider(pageKey.installId)
          .overrideWithValue(capabilities),
      onlinePlayActionProvider.overrideWithValue(BrowsePlay()),
      nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
      if (clock != null) onlineClockProvider.overrideWithValue(clock),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          body: Column(
            children: [
              ?outside,
              const Expanded(
                child: SourcePage(pageKey: pageKey, sourceName: 'Audius'),
              ),
            ],
          ),
        ),
      ),
      GoRoute(
        path: onlinePluginStoreLocation,
        builder: (_, _) => const Scaffold(body: Text('plugin store')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        theme: buildKanaruTheme(brightness: brightness),
        locale: const Locale('vi'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
          ),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pump();
  return ShellHandle(page, router);
}
