import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/kanaru.dart';
import 'package:kanaru/src/router/app_router.dart';
import 'package:kanaru/src/shell/ui/mobile_shell.dart';

import 'package:kanaru/src/router/ui/kanaru_app.dart' show KanaruApp;

import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../support/app_harness.dart';
import '../support/nav_fixture.dart';
import '../support/bottom_bar_finders.dart';

class _Fake implements KanaruExtension {
  @override
  String get id => 'fake';
  @override
  void register(ExtensionRegistry r) {
    r
      ..addNavItem(
        NavItem(
          id: 'fake',
          path: '/fake',
          icon: KIcons.extension,
          selectedIcon: KIcons.extensionSelected,
          label: (_) => 'FakeNav',
          order: 45,
        ),
      )
      ..addRoute(
        GoRoute(path: '/fake', builder: (_, _) => const Text('fake page')),
      )
      ..addRoute(
        GoRoute(path: '/hidden', builder: (_, _) => const Text('hidden page')),
      )
      ..addRoute(
        GoRoute(
          path: '/album/:id',
          builder: (_, state) => Text('album ${state.pathParameters['id']}'),
        ),
      );
  }
}

class _Early implements KanaruExtension {
  @override
  String get id => 'early';
  @override
  void register(ExtensionRegistry r) {
    r
      ..addNavItem(
        NavItem(
          id: 'early',
          path: '/early',
          icon: KIcons.bolt,
          selectedIcon: KIcons.boltSelected,
          label: (_) => 'EarlyNav',
          order: 1,
        ),
      )
      ..addRoute(
        GoRoute(path: '/early', builder: (_, _) => const Text('early page')),
      );
  }
}

class _Orphan implements KanaruExtension {
  @override
  String get id => 'orphan';
  @override
  void register(ExtensionRegistry r) => r.addNavItem(
    NavItem(
      id: 'orphan',
      path: '/orphan',
      icon: KIcons.placeholder,
      selectedIcon: KIcons.placeholder,
      label: (_) => 'Orphan',
      order: 1,
    ),
  );
}

Future<void> _pump(
  WidgetTester tester,
  double width, {
  List<KanaruExtension> extra = const [],
  bool builtIns = false,
}) async {
  // A second app in one test replaces the first: take the first down fully,
  // so the providers the sidebar watches finish disposing (a timer each).
  if (find.byType(KanaruApp).evaluate().isNotEmpty) await unmountApp(tester);
  await pumpKanaruApp(
    tester,
    width: width,
    extensions: builtIns
        ? [...builtInExtensions, ...extra]
        : [const NavFixture(), ...extra],
  );
}

double _sidebarWidth(WidgetTester tester) =>
    tester.getSize(find.byKey(const ValueKey('sidebar'))).width;

void main() {
  testWidgets('360 px: bottom bar with one icon per tab, no top bar', (
    tester,
  ) async {
    await _pump(tester, 360);
    expect(bottomBar(), findsOneWidget);
    expect(bottomBarButtons(), findsNWidgets(3));
    expect(_byTooltip('Show or hide the sidebar'), findsNothing);
  });

  testWidgets('tapping a tab changes the page', (tester) async {
    await _pump(tester, 360);
    expect(find.text('page /beta'), findsNothing);
    await tester.tap(_byTooltip('Beta'));
    await tester.pumpAndSettle();
    expect(find.text('page /beta'), findsOneWidget);
  });

  testWidgets('a pushed page hides the bar and system back returns', (
    tester,
  ) async {
    await _pump(tester, 360);
    final router = GoRouter.of(tester.element(find.byType(Scaffold).first));
    router.push('/gear');
    await tester.pumpAndSettle();
    expect(find.text('page /gear'), findsOneWidget);
    expect(bottomBar(), findsNothing);

    final handled = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(handled, isTrue);
    expect(find.text('page /gear'), findsNothing);
    expect(find.text('page /'), findsOneWidget);
    expect(bottomBar(), findsOneWidget);
  });

  testWidgets('desktop pushed item opens from the sidebar and Back returns', (
    tester,
  ) async {
    await _pump(tester, 1280);
    await tester.tap(find.text('Gear'));
    await tester.pumpAndSettle();
    expect(find.text('page /gear'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('page /gear'), findsNothing);
    expect(find.byKey(const ValueKey('sidebar')), findsOneWidget);
  });

  group('built-in Settings page', () {
    testWidgets('mobile Settings opens from Home and hides the bar', (
      tester,
    ) async {
      await _pump(tester, 360, builtIns: true);
      await tester.tap(_byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Appearance'), findsOneWidget);
      expect(bottomBar(), findsNothing);
      await tester.tap(_byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(bottomBar(), findsOneWidget);
    });

    testWidgets('mobile system back from Settings returns to Home', (
      tester,
    ) async {
      await _pump(tester, 360, builtIns: true);
      await tester.tap(_byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Appearance'), findsOneWidget);

      final handled = await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(handled, isTrue);
      expect(find.text('Appearance'), findsNothing);
      expect(bottomBar(), findsOneWidget);
      expect(_byTooltip('Settings'), findsOneWidget);
    });

    testWidgets('desktop Settings opens from the sidebar and Back returns', (
      tester,
    ) async {
      await _pump(tester, 1280, builtIns: true);
      // Settings ends the sidebar's one scrolling list: scroll to it.
      await tester.ensureVisible(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Appearance'), findsOneWidget);
      await tester.tap(_byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Appearance'), findsNothing);
      expect(find.byKey(const ValueKey('sidebar')), findsOneWidget);
    });
  });

  testWidgets('desktop Home button goes to / even with a lower-order tab', (
    tester,
  ) async {
    await _pump(tester, 1280, extra: [_Early()]);
    expect(find.text('early page'), findsOneWidget);
    await tester.tap(_byTooltip('Home'));
    await tester.pumpAndSettle();
    expect(find.text('early page'), findsNothing);
    expect(find.text('page /'), findsOneWidget);
  });

  testWidgets('1199 px is mobile, 1200 px is desktop', (tester) async {
    // The mobile shell has no bar from 600 wide: its mark is the menu button.
    await _pump(tester, 1199);
    expect(bottomBar(), findsNothing);
    expect(find.byType(MobileShell), findsOneWidget);
    expect(_byTooltip('Show or hide the sidebar'), findsNothing);
    await _pump(tester, 1200);
    expect(find.byType(MobileShell), findsNothing);
    expect(_byTooltip('Show or hide the sidebar'), findsOneWidget);
  });

  testWidgets('1280 px: top bar and sidebar toggles 240 and 72', (
    tester,
  ) async {
    await _pump(tester, 1280);
    expect(find.text('Hilody'), findsOneWidget);
    expect(_sidebarWidth(tester), 240);
    await tester.tap(_byTooltip('Show or hide the sidebar'));
    await tester.pumpAndSettle();
    expect(_sidebarWidth(tester), 72);
    await tester.tap(_byTooltip('Show or hide the sidebar'));
    await tester.pumpAndSettle();
    expect(_sidebarWidth(tester), 240);
  });

  testWidgets('desktop back and forward follow visited pages', (tester) async {
    await _pump(tester, 1280);
    await tester.tap(find.text('Beta'));
    await tester.pumpAndSettle();
    expect(find.text('page /beta'), findsOneWidget);
    await tester.tap(_byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('page /beta'), findsNothing);
    await tester.tap(_byTooltip('Forward'));
    await tester.pumpAndSettle();
    expect(find.text('page /beta'), findsOneWidget);
  });

  testWidgets('an extension nav item and route appear in both shells', (
    tester,
  ) async {
    await _pump(tester, 360, extra: [_Fake()]);
    expect(bottomBarButtons(), findsNWidgets(4));
    await tester.tap(_byTooltip('FakeNav'));
    await tester.pumpAndSettle();
    expect(find.text('fake page'), findsOneWidget);

    await _pump(tester, 1280, extra: [_Fake()]);
    expect(find.text('FakeNav'), findsOneWidget);
  });

  testWidgets('a route without a nav item opens above the shell', (
    tester,
  ) async {
    await _pump(tester, 360, extra: [_Fake()]);
    final router = GoRouter.of(tester.element(find.byType(Scaffold).first));
    router.push('/hidden');
    await tester.pumpAndSettle();
    expect(find.text('hidden page'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('hidden page'), findsNothing);
  });

  testWidgets('an extension route with a path parameter works', (tester) async {
    await _pump(tester, 360, extra: [_Fake()]);
    final router = GoRouter.of(tester.element(find.byType(Scaffold).first));
    router.push('/album/42');
    await tester.pumpAndSettle();
    expect(find.text('album 42'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('album 42'), findsNothing);
    expect(bottomBar(), findsOneWidget);
  });

  testWidgets('a nav item without a route fails router creation', (
    tester,
  ) async {
    final registry = ExtensionRegistry()..install([_Orphan()]);
    expect(() => buildRouter(registry), throwsStateError);
  });

  testWidgets('shell labels follow the locale', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('vi')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await _pump(tester, 1280);
    expect(_byTooltip('Hiện hoặc ẩn thanh bên'), findsOneWidget);
    expect(_byTooltip('Quay lại'), findsOneWidget);
  });
}

/// flutter_test's `find.byTooltip` does not match the `Tooltip` of material_ui.
Finder _byTooltip(String message) =>
    find.byWidgetPredicate((w) => w is Tooltip && w.message == message);
