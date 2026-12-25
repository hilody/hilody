import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:material_ui/material_ui.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../support/app_harness.dart';
import '../support/bottom_bar_finders.dart';
import '../support/nav_fixture.dart';

String _location(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(Scaffold).first))
        .routerDelegate
        .currentConfiguration
        .uri
        .path;

Future<bool> _back(WidgetTester tester) async {
  final handled = await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  return handled;
}

/// What the app told the platform: whether it handles Back, and exits.
class _PlatformLog {
  final handlesBack = <bool>[];
  int exits = 0;
}

_PlatformLog _recordPlatform(WidgetTester tester) {
  final log = _PlatformLog();
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
        log.handlesBack.add(call.arguments as bool);
      } else if (call.method == 'SystemNavigator.pop') {
        log.exits++;
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  return log;
}

void main() {
  const w = 400.0, h = 800.0;

  group('Back at the root of a branch other than Home', () {
    testWidgets('Search: the platform is told, Back goes Home, then exits', (
      tester,
    ) async {
      final log = _recordPlatform(tester);
      await pumpHilodyApp(tester, width: w, height: h);
      await openSearch(tester);
      expect(_location(tester), '/search');
      // The route claims Back, so predictive back reaches the app.
      expect(log.handlesBack.last, isTrue);

      expect(await _back(tester), isTrue);
      expect(_location(tester), '/');
      expect(log.handlesBack.last, isFalse);
      expect(log.exits, 0);

      expect(await _back(tester), isTrue);
      expect(log.exits, 1);
      await unmountApp(tester);
    });

    testWidgets('Settings: the platform is told, Back goes Home', (
      tester,
    ) async {
      final log = _recordPlatform(tester);
      await pumpHilodyApp(tester, width: w, height: h);
      await openSettings(tester);
      expect(_location(tester), '/settings');
      expect(log.handlesBack.last, isTrue);

      expect(await _back(tester), isTrue);
      expect(_location(tester), '/');
      expect(log.handlesBack.last, isFalse);
    });

    testWidgets('a page pushed inside Search pops before Back goes Home', (
      tester,
    ) async {
      await pumpHilodyApp(
        tester,
        extensions: [const NavFixture()],
        width: w,
        height: h,
      );
      await openSearch(tester);
      GoRouter.of(tester.element(find.byType(Scaffold).first))
          .push('/search/result');
      await tester.pumpAndSettle();
      expect(find.text('search result'), findsOneWidget);

      expect(await _back(tester), isTrue);
      expect(find.text('search result'), findsNothing);
      expect(_location(tester), '/search');

      expect(await _back(tester), isTrue);
      expect(_location(tester), '/');
    });
  });

  testWidgets('Settings opened from the shell lands on its root', (
    tester,
  ) async {
    final c = await pumpHilodyApp(tester, width: w, height: h);
    c.read(routerProvider).go('/settings/about');
    await tester.pumpAndSettle();
    expect(_location(tester), '/settings/about');

    c.read(routerProvider).go('/');
    await tester.pumpAndSettle();
    await openSettings(tester);
    expect(_location(tester), '/settings');
  });

  group('a branch keeps its state when left and re-entered', () {
    Future<void> pump(WidgetTester tester) => pumpHilodyApp(
      tester,
      extensions: [const NavFixture()],
      width: w,
      height: h,
    );

    testWidgets('typed text in Search', (tester) async {
      await pump(tester);
      await openSearch(tester);
      await tester.enterText(find.byType(TextField), 'hello');
      await tester.pumpAndSettle();

      await tester.tap(bottomBarButton('Beta'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);

      await openSearch(tester);
      expect(find.text('hello'), findsOneWidget);
    });

    testWidgets('a page pushed inside Search', (tester) async {
      await pump(tester);
      await openSearch(tester);
      GoRouter.of(tester.element(find.byType(Scaffold).first))
          .push('/search/result');
      await tester.pumpAndSettle();

      await tester.tap(bottomBarButton('Beta'));
      await tester.pumpAndSettle();
      expect(find.text('page /beta'), findsOneWidget);

      await openSearch(tester);
      expect(find.text('search result'), findsOneWidget);
    });

    testWidgets('a page pushed inside another tab', (tester) async {
      await pump(tester);
      await tester.tap(bottomBarButton('Beta'));
      await tester.pumpAndSettle();
      GoRouter.of(tester.element(find.byType(Scaffold).first)).push('/gamma');
      await tester.pumpAndSettle();

      await openSearch(tester);
      await tester.tap(bottomBarButton('Beta'));
      await tester.pumpAndSettle();
      expect(find.text('page /gamma'), findsOneWidget);
    });
  });
}
