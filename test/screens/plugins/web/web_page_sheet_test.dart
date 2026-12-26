import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/screens/plugins/web/web_page_host.dart';
import 'package:hilody/src/shell/ui/desktop_shell.dart';
import 'package:hilody/src/shell/ui/mobile_shell.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../support/app_harness.dart';
import '../../../support/fake_web_view.dart';
import '../../../support/icon_button_finders.dart';
import '../support/page_fixtures.dart';
import 'web_page_support.dart';

Finder get _page => find.byType(WebPageView);

/// The area a pull closes the page from, away from its buttons.
Offset _bar(WidgetTester tester) =>
    tester.getTopLeft(find.byType(AppBar)) + const Offset(56, 4);

Future<void> _open(WidgetTester tester, String url) async {
  unawaited(
    tester
        .state<WebPageHostState>(find.byType(WebPageHost))
        .open('id-demo', Uri.parse(url)),
  );
}

void main() {
  Future<WebRig> open(WidgetTester tester) async {
    final rig = WebRig(tester);
    await rig.open();
    await rig.commit(homeUrl);
    rig.web.log.clear();
    return rig;
  }

  testWidgets('a pull past a quarter on the top bar closes the page', (
    tester,
  ) async {
    final rig = await open(tester);

    await tester.dragFrom(_bar(tester), const Offset(0, 100));
    await rig.settle();
    expect(rig.screenOpen, isTrue);
    expect(rig.web.log, isNot(contains('load about:blank')));

    tester.testTextInput.log.clear();
    await tester.dragFrom(_bar(tester), const Offset(0, 300));
    await tester.pump();
    expect(
      tester.testTextInput.log.map((c) => c.method),
      contains('TextInput.hide'),
    );
    await rig.settle();

    expect(rig.screenOpen, isFalse);
    expect(
      rig.web.log,
      containsAllInOrder(['stopLoading', 'load about:blank', 'dispose']),
    );
  });

  testWidgets('✕ slides the page away without waiting for a stuck page', (
    tester,
  ) async {
    final rig = await open(tester);
    rig.web.finishesBlank = false;

    await tester.tap(byIconButton('Close'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getTopLeft(find.byType(AppBar)).dy, greaterThan(0));
    await tester.pump(const Duration(milliseconds: 600));
    // Gone from the screen, still held: the engine has not let go of it.
    expect(_page, findsNothing);
    expect(rig.screenOpen, isTrue);
    expect(rig.web.log, isNot(contains('dispose')));

    await tester.pump(const Duration(seconds: 3));
    await rig.settle();
    expect(rig.screenOpen, isFalse);
  });

  testWidgets('a tap on the address edits it; a pull then does nothing', (
    tester,
  ) async {
    final rig = await open(tester);
    await tester.tap(find.textContaining('example.com'));
    await rig.settle();
    expect(find.byType(TextField), findsOneWidget);

    await tester.dragFrom(_bar(tester), const Offset(0, 500));
    await rig.settle();
    await tester.dragFrom(
      tester.getCenter(byIconButton('Close')),
      const Offset(0, 500),
    );
    await rig.settle();

    expect(tester.getTopLeft(find.byType(AppBar)).dy, 0);
    expect(find.byType(TextField), findsOneWidget);
    expect(rig.web.log, isNot(contains('load about:blank')));
  });

  // A WebView or a button that holds the focus makes autofocus do nothing.
  testWidgets('a tap on the address focuses it though another has the focus', (
    tester,
  ) async {
    final rig = await open(tester);
    void takeFocus() => Focus.of(
      tester.element(
        find.descendant(of: byIconButton('Close'), matching: find.byType(Icon)),
      ),
    ).requestFocus();
    takeFocus();
    await tester.pump();

    await tester.tap(find.textContaining('example.com'));
    await rig.settle();

    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.focusNode.hasFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);

    takeFocus();
    await rig.settle();
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('✕ ends the page only once it has slid away', (tester) async {
    final rig = await open(tester);

    await tester.tap(byIconButton('Close'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getTopLeft(find.byType(AppBar)).dy, greaterThan(0));
    expect(rig.web.log, isNot(contains('stopLoading')));

    await rig.settle();
    expect(
      rig.web.log,
      containsAllInOrder(['stopLoading', 'load about:blank', 'dispose']),
    );
  });

  testWidgets('a process that dies under the finger closes the page', (
    tester,
  ) async {
    final rig = await open(tester);
    final finger = await tester.startGesture(_bar(tester));
    await finger.moveBy(const Offset(0, 100));
    await tester.pump();

    rig.view.params.onRenderProcessGone!(
      rig.view.controller,
      RenderProcessGoneDetail(didCrash: true),
    );
    await rig.settle();
    await finger.up();
    await rig.settle();

    expect(rig.screenOpen, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a second page replaces the first: one view lives', (
    tester,
  ) async {
    final rig = await open(tester);

    await _open(tester, '${homeUrl}two');
    await rig.settle();
    expect(rig.web.views, hasLength(2));
    expect(rig.web.views.first.disposed, isTrue);
    rig.view.create();
    await rig.settle();
    expect(rig.web.log, contains('load ${homeUrl}two'));
    expect(rig.web.views.where((v) => !v.disposed), hasLength(1));
  });

  testWidgets('two opens at once make one view', (tester) async {
    final rig = await open(tester);

    await _open(tester, '${homeUrl}two');
    await _open(tester, '${homeUrl}three');
    await rig.settle();

    expect(rig.web.views, hasLength(2));
    rig.view.create();
    await rig.settle();
    expect(rig.web.log, contains('load ${homeUrl}three'));
  });

  testWidgets('a page asked for while one leaves opens after it', (
    tester,
  ) async {
    final rig = await open(tester);
    rig.web.finishesBlank = false;
    await tester.tap(byIconButton('Close'));
    await tester.pump(const Duration(milliseconds: 100));

    await _open(tester, '${homeUrl}two');
    await tester.pump(const Duration(milliseconds: 100));
    expect(rig.web.views, hasLength(1));
    await tester.pump(const Duration(seconds: 3));
    await rig.settle();

    expect(rig.web.views, hasLength(2));
    expect(rig.web.views.first.disposed, isTrue);
    expect(_page, findsOneWidget);
    expect(tester.getTopLeft(find.byType(AppBar)).dy, 0);
  });

  testWidgets('✕ while the data goes closes, and no page comes back', (
    tester,
  ) async {
    final rig = await open(tester);
    rig.web.finishesBlank = false;
    await rig.tap('Options');
    await tester.tap(find.text('Clear website data'));
    await rig.settle();
    await tester.tap(find.text('Clear'));
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(byIconButton('Close'));
    await tester.pump(const Duration(seconds: 3));
    await rig.settle();

    expect(rig.screenOpen, isFalse);
    expect(rig.web.views, hasLength(1));
  });

  testWidgets('a slow data removal holds the next page, not ✕', (tester) async {
    final rig = await open(tester);
    final held = rig.clearHeld = Completer<void>();
    await rig.tap('Options');
    await tester.tap(find.text('Clear website data'));
    await rig.settle();
    await tester.tap(find.text('Clear'));
    await rig.settle();
    await rig.tap('Close');
    expect(rig.screenOpen, isFalse);

    await _open(tester, '${homeUrl}two');
    await rig.settle();
    expect(rig.web.views, hasLength(1));
    expect(rig.screenOpen, isFalse);

    held.complete();
    await rig.settle();
    expect(rig.web.views, hasLength(2));
    rig.view.create();
    await rig.settle();
    expect(rig.web.log, contains('load ${homeUrl}two'));
  });

  testWidgets('✕ during a slow data removal: no page comes back', (
    tester,
  ) async {
    final rig = await open(tester);
    final held = rig.clearHeld = Completer<void>();
    await rig.tap('Options');
    await tester.tap(find.text('Clear website data'));
    await rig.settle();
    await tester.tap(find.text('Clear'));
    await rig.settle();
    await rig.tap('Close');

    held.complete();
    await rig.settle();

    expect(rig.screenOpen, isFalse);
    expect(rig.web.views, hasLength(1));
  });

  testWidgets('a route change behind the page closes it', (tester) async {
    final rig = await open(tester);

    rig.router.go('/other');
    await rig.settle();

    expect(rig.screenOpen, isFalse);
    expect(rig.web.log, contains('dispose'));
    expect(find.text('other page'), findsOneWidget);
  });

  testWidgets('a page under a full page closes though it cannot animate', (
    tester,
  ) async {
    final rig = await open(tester);
    unawaited(
      Navigator.of(
        tester.element(find.byType(WebPageHost)),
        rootNavigator: true,
      ).push(MaterialPageRoute<void>(builder: (_) => const Scaffold())),
    );
    await rig.settle();

    rig.rows.add(const []);
    await rig.settle();
    await tester.pump(const Duration(seconds: 2));
    await rig.settle();

    expect(rig.web.log, contains('dispose'));
    expect(rig.screenOpen, isFalse);
  });

  testWidgets('a page held back does not open over where the user went', (
    tester,
  ) async {
    final rig = await open(tester);
    final held = rig.clearHeld = Completer<void>();
    await rig.tap('Options');
    await tester.tap(find.text('Clear website data'));
    await rig.settle();
    await tester.tap(find.text('Clear'));
    await rig.settle();
    await rig.tap('Close');
    await _open(tester, '${homeUrl}two');
    await rig.settle();
    rig.router.go('/other');
    await rig.settle();
    expect(rig.screenOpen, isFalse);

    held.complete();
    await rig.settle();

    expect(rig.screenOpen, isFalse);
  });

  testWidgets('a dead process leaves a pull page above alone', (tester) async {
    final rig = await open(tester);
    unawaited(
      Navigator.of(
        tester.element(find.byType(WebPageHost)),
        rootNavigator: true,
      ).push(
        KPullPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('lyrics')),
        ),
      ),
    );
    await rig.settle();

    rig.view.params.onRenderProcessGone!(
      rig.view.controller,
      RenderProcessGoneDetail(didCrash: true),
    );
    await rig.settle();
    await tester.pump(const Duration(seconds: 2));

    expect(find.text('lyrics'), findsOneWidget);
  });

  testWidgets('Back goes behind once a stuck page has slid away', (
    tester,
  ) async {
    final rig = WebRig(tester);
    await rig.open();
    await rig.commit(homeUrl);
    await rig.tap('Close');
    unawaited(rig.router.push('/other'));
    await rig.settle();
    await _open(tester, homeUrl);
    await rig.settle();
    rig.view.create();
    await rig.settle();
    rig.web.finishesBlank = false;

    await tester.tap(byIconButton('Close'));
    for (var frame = 0; frame < 8; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(_page, findsNothing);
    expect(rig.screenOpen, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('other page'), findsNothing);
    await tester.pump(const Duration(seconds: 3));
    await rig.settle();
  });

  group('in the app shell', () {
    late FakeWebViewPlatform web;

    Future<void> settle(WidgetTester tester) async {
      for (var frame = 0; frame < 12; frame++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<({ProviderContainer container, GoRouter router})> start(
      WidgetTester tester, {
      required double width,
    }) async {
      web = FakeWebViewPlatform.install();
      final container = await pumpHilodyApp(
        tester,
        width: width,
        overrides: [
          installedPluginsProvider.overrideWith(
            (ref) => Stream.value([pageRow()]),
          ),
          networkCostProvider.overrideWithValue(
            FakeNetwork(NetworkCostLevel.unmetered),
          ),
        ],
      );
      final shell = width < 1200 ? MobileShell : DesktopShell;
      return (
        container: container,
        router: GoRouter.of(tester.element(find.byType(shell))),
      );
    }

    Future<void> openPage(WidgetTester tester) async {
      await _open(tester, homeUrl);
      await settle(tester);
      web.views.last.create();
      await settle(tester);
    }

    testWidgets('a window that turns wide and back keeps the page', (
      tester,
    ) async {
      await start(tester, width: 1100);
      await openPage(tester);

      for (final width in [1300.0, 1100.0]) {
        tester.view.physicalSize = Size(width, 800);
        await settle(tester);
        expect(_page, findsOneWidget, reason: '$width');
      }

      expect(web.views, hasLength(1));
      expect(web.views.single.disposed, isFalse);
    });

    // A shell built anew registers its Back listener after the page's.
    testWidgets('Back leaves the covered shell alone', (tester) async {
      final app = await start(tester, width: 400);
      app.router.go('/library');
      await settle(tester);
      final tab = app.router.state.uri.path;
      await openPage(tester);
      tester.view.physicalSize = const Size(1300, 800);
      await settle(tester);
      tester.view.physicalSize = const Size(400, 800);
      await settle(tester);

      await tester.binding.handlePopRoute();
      await settle(tester);

      expect(find.byType(WebPageView, skipOffstage: false), findsNothing);
      expect(app.router.state.uri.path, tab);
    });

    testWidgets('Ctrl+F behind the page does nothing', (tester) async {
      final app = await start(tester, width: 1300);
      await openPage(tester);
      String top() =>
          app.router.routerDelegate.currentConfiguration.last.matchedLocation;
      final before = top();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await settle(tester);

      expect(top(), before);
      expect(_page, findsOneWidget);
    });

    testWidgets('Back leaves a covered selection panel alone', (tester) async {
      final app = await start(tester, width: 400);
      // A real track: the panel drops ids that are not in the library.
      final db = app.container.read(appDatabaseProvider);
      final track = await tester.runAsync(() async {
        final source = await addSource(db);
        return TrackId(await addTrack(db, source, locator: 'a.flac'));
      });
      app.container.read(librarySelectionProvider.notifier)
        ..toggle(track!)
        ..setExpanded(true);
      await settle(tester);
      await openPage(tester);
      // The panel is built again: its Back listener takes the newest turn.
      tester.platformDispatcher.textScaleFactorTestValue = 1.2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await settle(tester);

      await tester.binding.handlePopRoute();
      await settle(tester);

      expect(find.byType(WebPageView, skipOffstage: false), findsNothing);
      expect(app.container.read(librarySelectionProvider).expanded, isTrue);
    });
  });
}
