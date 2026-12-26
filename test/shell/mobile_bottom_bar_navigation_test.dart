import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/router/state/router_provider.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../support/app_harness.dart';
import '../support/bottom_bar_finders.dart';
import '../support/icon_button_finders.dart';

String _location(WidgetTester tester, GoRouter router) =>
    router.routerDelegate.currentConfiguration.uri.path;

void main() {
  const w = 400.0, h = 800.0;

  testWidgets('the bar has five buttons: Home, Library, Playlists, Online, '
      'Settings', (tester) async {
    await pumpHilodyApp(tester, width: w, height: h);
    expect(bottomBarLabels(tester), [
      'Home',
      'Library',
      'Playlists',
      'Online',
      'Settings',
    ]);
    expect(bottomBarSelectedLabel(tester), 'Home');
  });

  testWidgets('Settings is never highlighted and opens its root', (
    tester,
  ) async {
    final c = await pumpHilodyApp(tester, width: w, height: h);
    final router = c.read(routerProvider);
    for (final path in ['/', '/search', '/playlists']) {
      router.go(path);
      await tester.pumpAndSettle();
      expect(bottomBarSelectedLabel(tester), isNot('Settings'), reason: path);
    }
    router.go('/settings/about');
    await tester.pumpAndSettle();
    router.go('/');
    await tester.pumpAndSettle();
    await openSettings(tester);
    expect(_location(tester, router), '/settings');
    // The Settings branch has no bar at all.
    expect(bottomBar(), findsNothing);
  });

  testWidgets('a tab left on a sidebar child opens its root; Library keeps its '
      'list', (tester) async {
    final c = await pumpHilodyApp(tester, width: w, height: h);
    final router = c.read(routerProvider);
    for (final (page, label, lands) in [
      ('/playlists/history', 'Playlists', '/playlists'),
      ('/library/albums', 'Library', '/library/albums'),
    ]) {
      router.go(page);
      await tester.pumpAndSettle();
      router.go('/');
      await tester.pumpAndSettle();
      await tester.tap(bottomBarButton(label));
      await tester.pumpAndSettle();
      expect(_location(tester, router), lands, reason: page);
    }
    await unmountApp(tester);
  });

  group('Search from the header', () {
    for (final (label, path) in [
      ('Home', '/'),
      ('Library', '/library'),
      ('Playlists', '/playlists'),
    ]) {
      testWidgets('from $label: bar stays, none lit, no magnifier, Back goes '
          'Home', (tester) async {
        final c = await pumpHilodyApp(tester, width: w, height: h);
        final router = c.read(routerProvider);
        router.go(path);
        await tester.pumpAndSettle();
        expect(bottomBarSelectedLabel(tester), label);
        await openSearch(tester);
        expect(_location(tester, router), '/search');
        expect(bottomBar(), findsOneWidget);
        expect(bottomBarSelectedLabel(tester), isNull);
        expect(byIconButton('Search'), findsNothing);
        // The search screen has its own row: back and the field.
        expect(byIconButton('Back'), findsOneWidget);
        expect(byIconButton('Menu'), findsNothing);

        expect(await tester.binding.handlePopRoute(), isTrue);
        await tester.pumpAndSettle();
        expect(_location(tester, router), '/');
        await unmountApp(tester);
      });
    }

    testWidgets('no magnifier on Settings pages or on a child page', (
      tester,
    ) async {
      final c = await pumpHilodyApp(tester, width: w, height: h);
      await openSettings(tester);
      expect(byIconButton('Search'), findsNothing);
      c.read(routerProvider).go('/playlists/favorites');
      await tester.pumpAndSettle();
      expect(byIconButton('Search'), findsNothing);
      await unmountApp(tester);
    });
  });

  group('desktop is unchanged', () {
    testWidgets('no bottom bar; Search stays in the top bar and Settings at '
        'the sidebar foot', (tester) async {
      await pumpHilodyApp(tester, width: 1400, height: 900);
      expect(bottomBar(), findsNothing);
      expect(byIconButton('Search'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
    });
  });
}
