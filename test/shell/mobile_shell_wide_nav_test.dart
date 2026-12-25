import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/online/state/actions/online_favorite_locators_provider.dart';
import 'package:hilody/src/plugins/data/install/plugin_activity.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/store_ops.dart'
    show pluginIconProvider;
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/shell/ui/mobile_sidebar.dart';
import 'package:material_ui/material_ui.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../online/ui/online_ui_support.dart';
import '../support/app_harness.dart';
import '../support/bottom_bar_finders.dart';
import '../support/icon_button_finders.dart';

/// Starting pages, one per tab that has the shell's header.
const _roots = ['/', '/library/songs', '/playlists', '/online'];

/// The destinations the bar used to give, by sidebar label, and the exact
/// location each row leads to (Library as its six lists).
const _destinations = [
  ('Home', '/'),
  ('Songs', '/library/songs'),
  ('Albums', '/library/albums'),
  ('Artists', '/library/artists'),
  ('Genres', '/library/genres'),
  ('Languages', '/library/languages'),
  ('Folders', '/library/folders'),
  ('Playlists', '/playlists'),
  ('Online', '/online'),
  ('Settings', '/settings'),
];

String _where(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(Scaffold).first))
        .routerDelegate
        .currentConfiguration
        .uri
        .path;

Finder _row(String label) =>
    find.descendant(of: find.byType(MobileSidebar), matching: find.text(label));

/// Checks the menu button and the sidebar on the page the app is showing.
Future<void> _reachesEverything(
  WidgetTester tester,
  ProviderContainer container,
  String root,
) async {
  final router = container.read(routerProvider);
  for (final (label, path) in _destinations) {
    router.go(root);
    await tester.pumpAndSettle();
    expect(bottomBar(), findsNothing, reason: root);
    expect(byIconButton('Menu'), findsOneWidget, reason: 'menu on $root');
    await tester.tap(byIconButton('Menu'));
    await tester.pumpAndSettle();
    expect(_row(label), findsOneWidget, reason: '$label from $root');
    // The footer rows end the sidebar's scrolling list: scroll to the row.
    await tester.ensureVisible(_row(label));
    await tester.pumpAndSettle();
    await tester.tap(_row(label));
    await tester.pumpAndSettle();
    expect(_where(tester), path, reason: '$label from $root');
  }
}

void main() {
  for (final root in _roots) {
    testWidgets('no bar: from $root the menu button leads everywhere', (
      tester,
    ) async {
      final c = await pumpHilodyApp(tester, width: 800, height: 600);
      await _reachesEverything(tester, c, root);
      await unmountApp(tester);
    });
  }

  testWidgets('no bar: Back on Search returns to a page with the menu button', (
    tester,
  ) async {
    final c = await pumpHilodyApp(tester, width: 800, height: 600);
    c.read(routerProvider).go('/search');
    await tester.pumpAndSettle();
    expect(bottomBar(), findsNothing);
    await tester.tap(byIconButton('Back'));
    await tester.pumpAndSettle();
    expect(_where(tester), '/');
    expect(byIconButton('Menu'), findsOneWidget);
    await unmountApp(tester);
  });

  testWidgets('no bar: Online with a source installed leads everywhere', (
    tester,
  ) async {
    final c = await pumpHilodyApp(
      tester,
      width: 800,
      height: 600,
      overrides: [
        installedPluginsProvider.overrideWith(
          (ref) => Stream.value([audiusInstalled()]),
        ),
        pluginRowsProvider.overrideWithValue(OnlineTestRows()),
        pluginActivityProvider.overrideWith(
          (ref) => Stream.value(const PluginActivitySnapshot()),
        ),
        pluginStreamingUnlockedProvider.overrideWithValue(true),
        pluginIconProvider.overrideWith((ref, id) async => null),
        installedPluginProvider(sourceId)
            .overrideWithValue(AsyncData(audius())),
        onlineFavoriteLocatorsProvider.overrideWith(
          (ref, installId) => Stream.value(const <String>{}),
        ),
      ],
    );
    await _reachesEverything(tester, c, '/online');
    await unmountApp(tester);
  });
}
