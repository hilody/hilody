import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_harness.dart';
import '../support/nav_fixture.dart';
import '../support/icon_button_finders.dart';
import '../support/bottom_bar_finders.dart';

/// A tab whose child page has a header with a back button, and an `ai`
/// top-bar action.
class _Pages implements HilodyExtension {
  const _Pages({this.ai = false});
  final bool ai;
  @override
  String get id => 'header-pages';
  @override
  void register(ExtensionRegistry r) {
    r
      ..addNavItem(
        NavItem(
          id: 'deep',
          path: '/deep',
          icon: KIcons.placeholder,
          selectedIcon: KIcons.placeholder,
          label: (_) => 'Deep',
          order: 300,
        ),
      )
      ..addRoute(
        GoRoute(
          path: '/deep',
          builder: (_, _) =>
              const Scaffold(body: PageHeader(title: 'deep root')),
          routes: [
            GoRoute(
              path: 'child',
              builder: (context, _) => Scaffold(
                body: PageHeader(title: 'deep child', onBack: context.pop),
              ),
            ),
          ],
        ),
      );
    if (ai) {
      r.addTopBarAction(
        TopBarAction(
          id: 'ai',
          order: 1,
          builder: (_) => const Text('ai action'),
        ),
      );
    }
  }
}

Future<void> _pump(WidgetTester tester, {bool ai = false}) => pumpHilodyApp(
  tester,
  extensions: [
    const NavFixture(),
    _Pages(ai: ai),
  ],
  width: 400,
);

void _go(WidgetTester tester, String path) =>
    GoRouter.of(tester.element(find.byType(Scaffold).first)).go(path);

void main() {
  testWidgets('a root page shows menu and AI in the header, no Search', (
    tester,
  ) async {
    await _pump(tester);
    expect(byIconButton('Menu'), findsOneWidget);
    expect(find.byIcon(KIcons.ai), findsOneWidget);
    expect(byIconButton('Search'), findsNothing); // its page is empty
    expect(byIconButton('Gear'), findsNothing); // Settings is not a header icon
    expect(byIconButton('Back'), findsNothing);
    // Order: menu, title, AI.
    final menu = tester.getCenter(byIconButton('Menu')).dx;
    final ai = tester.getCenter(find.byIcon(KIcons.ai)).dx;
    expect(menu, lessThan(ai));
  });

  testWidgets('a child page shows back and AI only', (tester) async {
    await _pump(tester);
    _go(tester, '/deep/child');
    await tester.pumpAndSettle();
    expect(find.text('deep child'), findsOneWidget);
    expect(byIconButton('Back'), findsOneWidget);
    expect(find.byIcon(KIcons.ai), findsOneWidget);
    expect(byIconButton('Menu'), findsNothing);
    expect(byIconButton('Search'), findsNothing);
  });

  testWidgets('the AI button is enabled and named after the chat', (
    tester,
  ) async {
    await _pump(tester);
    final button = iconButtonAround(tester, find.byIcon(KIcons.ai));
    expect(button.enabled, isTrue);
    expect(button.tooltip, 'AI chat');
  });

  testWidgets('a registered ai action does not hide the AI button', (
    tester,
  ) async {
    await _pump(tester, ai: true);
    expect(find.text('ai action'), findsOneWidget);
    expect(find.byIcon(KIcons.ai), findsOneWidget);
  });

  testWidgets('no magnifier while Search is empty; the page keeps the header', (
    tester,
  ) async {
    await _pump(tester);
    expect(byIconButton('Search'), findsNothing);
    await openSearch(tester);
    expect(find.text('page /search'), findsOneWidget);
    // On Search: menu and AI stay, no magnifier, the bar stays, none lit.
    expect(byIconButton('Menu'), findsOneWidget);
    expect(find.byIcon(KIcons.ai), findsOneWidget);
    expect(byIconButton('Search'), findsNothing);
    expect(bottomBar(), findsOneWidget);
    expect(bottomBarSelectedLabel(tester), isNull);
  });

  testWidgets('each header action is its icon plus padding', (tester) async {
    await _pump(tester);
    for (final tip in ['Menu']) {
      expect(
        tester.getSize(byIconButton(tip)),
        const Size(KIconSize.md + 16, KIconSize.md),
        reason: tip,
      );
    }
  });
}
