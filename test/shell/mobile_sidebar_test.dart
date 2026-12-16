import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/sleep_timer_provider.dart';
import 'package:hilody/src/shell/state/mobile_sidebar_state.dart';
import 'package:hilody/src/shell/ui/mobile_dock.dart';
import 'package:hilody/src/shell/ui/mobile_sidebar.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../playback/ui/sleep_timer/sleep_timer_modal_host.dart'
    show FakeSleepTimer, sleepEstimates;
import '../support/app_harness.dart';
import '../support/nav_fixture.dart';
import '../support/icon_button_finders.dart';
import '../support/bottom_bar_finders.dart';

/// A tab with a child item, to check that sub-items navigate by path.
class _Kid implements HilodyExtension {
  const _Kid();
  @override
  String get id => 'kid';
  @override
  void register(ExtensionRegistry r) {
    NavItem item(String id, String path, int order, {String? parentId}) =>
        NavItem(
          id: id,
          path: path,
          icon: KIcons.placeholder,
          selectedIcon: KIcons.placeholder,
          label: (_) => id[0].toUpperCase() + id.substring(1),
          order: order,
          mobileTab: parentId == null,
          parentId: parentId,
        );
    r
      ..addNavItem(item('parent', '/parent', 130))
      ..addNavItem(item('kid', '/parent/kid', 140, parentId: 'parent'))
      ..addRoute(
        GoRoute(
          path: '/parent',
          builder: (_, _) => const Text('parent page'),
          routes: [
            GoRoute(path: 'kid', builder: (_, _) => const Text('kid page')),
          ],
        ),
      );
  }
}

Future<_Handle> _pump(WidgetTester tester) async {
  final c = await pumpHilodyApp(
    tester,
    extensions: [const NavFixture(), const _Kid()],
    width: 400,
  );
  return _Handle(c);
}

class _Handle {
  _Handle(this.container);
  final ProviderContainer container;
  bool get open => container.read(mobileSidebarOpenProvider);
}

String _location(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(Scaffold).first))
        .routerDelegate
        .currentConfiguration
        .uri
        .path;

Future<void> _open(WidgetTester tester) async {
  await tester.tap(byIconButton('Menu').first);
  await tester.pumpAndSettle();
}

Finder _row(String label) =>
    find.descendant(of: find.byType(MobileSidebar), matching: find.text(label));

Finder _tab(String label) => bottomBarButton(label);

/// A point on the dimmed content (the sidebar is 256 wide, window 400).
const _scrim = Offset(340, 400);

void main() {
  testWidgets('closed: the sidebar is not shown', (tester) async {
    final h = await _pump(tester);
    expect(h.open, isFalse);
    expect(find.byType(MobileSidebar, skipOffstage: false), findsNothing);
  });

  testWidgets('mounted from the first frame of opening, gone after closing', (
    tester,
  ) async {
    final h = await _pump(tester);
    await tester.tap(byIconButton('Menu').first);
    await tester.pump();
    expect(find.byType(MobileSidebar, skipOffstage: false), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(MobileSidebar, skipOffstage: false), findsOneWidget);
    final mid = tester.getTopLeft(find.byType(MobileDock)).dx;
    expect(mid, inExclusiveRange(0, 256));
    await tester.pumpAndSettle();
    expect(find.byType(MobileSidebar), findsOneWidget);

    h.container.read(mobileSidebarOpenProvider.notifier).close();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(MobileSidebar, skipOffstage: false), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(MobileSidebar, skipOffstage: false), findsNothing);

    // Reopens as before.
    await _open(tester);
    expect(find.byType(MobileSidebar), findsOneWidget);
    expect(tester.getTopLeft(find.byType(MobileDock)).dx, closeTo(256, 1));
  });

  testWidgets('the header menu button opens it: head, items, footer', (
    tester,
  ) async {
    final h = await _pump(tester);
    await _open(tester);
    expect(h.open, isTrue);
    expect(_row('Hilody'), findsOneWidget);
    for (final label in [
      'Alpha',
      'Beta',
      'Gamma',
      'Parent',
      'Soon',
      'Kid',
      'Gear',
    ]) {
      expect(_row(label), findsOneWidget, reason: label);
    }
    // Content slid right by the sidebar width.
    final page = tester.getTopLeft(find.byType(MobileDock));
    expect(page.dx, closeTo(256, 1));
  });

  testWidgets('a tap on the dimmed content closes it', (tester) async {
    final h = await _pump(tester);
    await _open(tester);
    await tester.tapAt(_scrim);
    await tester.pumpAndSettle();
    expect(h.open, isFalse);
    expect(tester.getTopLeft(find.byType(MobileDock)).dx, closeTo(0, 1));
  });

  testWidgets('after closing, the page underneath takes taps again', (
    tester,
  ) async {
    final h = await _pump(tester);
    await _open(tester);
    await tester.tapAt(_scrim);
    await tester.pumpAndSettle();
    expect(h.open, isFalse);
    // The scrim is gone, not just transparent: the spring ends exactly at 0.
    expect(find.bySemanticsLabel('Close menu'), findsNothing);
    await tester.tap(_tab('Beta'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/beta');
  });

  testWidgets('dragging the content left closes it from 61 dp, not 59', (
    tester,
  ) async {
    final h = await _pump(tester);
    await _open(tester);
    await tester.dragFrom(_scrim, const Offset(-59, 0));
    await tester.pumpAndSettle();
    expect(h.open, isTrue);
    await tester.dragFrom(_scrim, const Offset(-61, 0));
    await tester.pumpAndSettle();
    expect(h.open, isFalse);
  });

  testWidgets('Back closes it first and leaves the page alone', (tester) async {
    final h = await _pump(tester);
    await tester.tap(_tab('Beta'));
    await tester.pumpAndSettle();
    await _open(tester);
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(h.open, isFalse);
    expect(_location(tester), '/beta');
  });

  testWidgets('choosing a tab item goes to that tab and closes', (
    tester,
  ) async {
    final h = await _pump(tester);
    await _open(tester);
    await tester.tap(_row('Beta'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/beta');
    expect(h.open, isFalse);
  });

  testWidgets('choosing a sub-item goes to its path', (tester) async {
    await _pump(tester);
    await _open(tester);
    await tester.tap(_row('Kid'));
    await tester.pumpAndSettle();
    expect(_location(tester), '/parent/kid');
    expect(find.text('kid page'), findsOneWidget);
  });

  testWidgets('Settings is pushed full screen', (tester) async {
    await _pump(tester);
    await _open(tester);
    await tester.tap(_row('Gear'));
    await tester.pumpAndSettle();
    expect(find.text('page /gear'), findsOneWidget);
    expect(bottomBar(), findsNothing);
  });

  testWidgets('the highlighted item only closes the sidebar', (tester) async {
    final h = await _pump(tester);
    GoRouter.of(tester.element(find.byType(Scaffold).first)).go('/parent/kid');
    await tester.pumpAndSettle();
    // The page has no header, so open it through the state.
    h.container.read(mobileSidebarOpenProvider.notifier).open();
    await tester.pumpAndSettle();
    // On /parent/kid the highlighted item is Kid; choosing it must not
    // navigate again.
    await tester.tap(_row('Kid'));
    await tester.pumpAndSettle();
    expect(h.open, isFalse);
    expect(_location(tester), '/parent/kid');
  });

  testWidgets('a coming-soon item is dimmed with a label and inert', (
    tester,
  ) async {
    final h = await _pump(tester);
    await _open(tester);
    expect(_row('Coming soon'), findsOneWidget);
    final label = tester.widget<Text>(_row('Soon'));
    final scheme = Theme.of(tester.element(_row('Soon'))).colorScheme;
    expect(label.style?.color, scheme.onSurface.withValues(alpha: 0.38));
    await tester.tap(_row('Soon'));
    await tester.pumpAndSettle();
    expect(h.open, isTrue);
    expect(_location(tester), '/');
  });

  testWidgets('rows are at least 48 dp tall', (tester) async {
    await _pump(tester);
    await _open(tester);
    expect(
      tester
          .getSize(
            find
                .ancestor(of: _row('Beta'), matching: find.byType(InkWell))
                .first,
          )
          .height,
      greaterThanOrEqualTo(48),
    );
  });

  testWidgets('reduced motion opens it at once', (tester) async {
    final h = await _pump(tester);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    await tester.tap(byIconButton('Menu').first);
    await tester.pump();
    await tester.pump();
    expect(h.open, isTrue);
    expect(tester.getTopLeft(find.byType(MobileDock)).dx, closeTo(256, 1));
  });

  testWidgets('an open sidebar survives a trip through the desktop shell', (
    tester,
  ) async {
    final h = await _pump(tester);
    await _open(tester);
    expect(h.open, isTrue);

    tester.view.physicalSize = const Size(1300, 800);
    await tester.pumpAndSettle();
    expect(find.byType(MobileSidebar), findsNothing); // desktop shell
    tester.view.physicalSize = const Size(400, 800);
    await tester.pumpAndSettle();

    // The new mobile shell shows what the state says: open, content pushed,
    // and the dimmed content closes it with one tap (no invisible scrim).
    expect(h.open, isTrue);
    expect(tester.getTopLeft(find.byType(MobileDock)).dx, closeTo(256, 1));
    await tester.tapAt(_scrim);
    await tester.pumpAndSettle();
    expect(h.open, isFalse);
    expect(tester.getTopLeft(find.byType(MobileDock)).dx, closeTo(0, 1));
  });

  group('one scrolling list', () {
    Future<_Handle> pumpShort(WidgetTester tester) async {
      final c = await pumpHilodyApp(
        tester,
        extensions: [const NavFixture(), const _Kid()],
        width: 400,
        height: 300,
        overrides: [
          hasCurrentTrackProvider.overrideWithValue(true),
          sleepTimerProvider.overrideWith(FakeSleepTimer.new),
          ...sleepEstimates(),
        ],
      );
      return _Handle(c);
    }

    double offset(WidgetTester tester) => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(MobileSidebar),
            matching: find.byType(Scrollable),
          ),
        )
        .position
        .pixels;

    Future<void> scrollSidebar(WidgetTester tester) async {
      final position = tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byType(MobileSidebar),
              matching: find.byType(Scrollable),
            ),
          )
          .position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
    }

    testWidgets('it opens at the top, also when reopened while sliding away', (
      tester,
    ) async {
      final h = await pumpShort(tester);
      await _open(tester);
      await scrollSidebar(tester);
      expect(offset(tester), greaterThan(0));

      // Closed and reopened after it is gone.
      h.container.read(mobileSidebarOpenProvider.notifier).close();
      await tester.pumpAndSettle();
      await _open(tester);
      expect(offset(tester), 0);

      // Reopened while the old one is still on its way out.
      await scrollSidebar(tester);
      h.container.read(mobileSidebarOpenProvider.notifier).close();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(MobileSidebar, skipOffstage: false), findsOneWidget);
      h.container.read(mobileSidebarOpenProvider.notifier).open();
      await tester.pump();
      expect(offset(tester), 0);
      await tester.pumpAndSettle();
      expect(offset(tester), 0);
    });

    testWidgets('a left inset of 47: 256 of content, the page slides 303', (
      tester,
    ) async {
      await pumpShort(tester);
      tester.view.padding = const FakeViewPadding(left: 47);
      addTearDown(tester.view.resetPadding);
      await tester.pump();
      await _open(tester);
      expect(tester.getSize(find.byType(MobileSidebar)).width, 303);
      expect(tester.getTopLeft(find.byType(MobileDock)).dx, closeTo(303, 1));
      expect(tester.getSize(find.text('Alpha')).width, lessThan(256));
      // The scrim still closes it: a tap right of the sidebar.
      await tester.tapAt(const Offset(380, 150));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byType(MobileDock)).dx, closeTo(0, 1));
    });

    testWidgets('the sleep row closes the sidebar and opens the sheet in one '
        'tap; focus goes back to the menu button of the page it was opened '
        'from, after two tabs were visited', (tester) async {
      final h = await pumpShort(tester);
      // Visit a second tab, so two headers (two menu buttons) are alive.
      await tester.tap(_tab('Beta'));
      await tester.pumpAndSettle();
      final menuRect = tester.getRect(byIconButton('Menu').hitTestable());
      await _open(tester);
      expect(h.open, isTrue);
      await scrollSidebar(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(MobileSidebar),
          matching: find.text('Sleep timer'),
        ),
      );
      // One frame after the tap: the sidebar is closing, the sheet is up.
      await tester.pump();
      expect(h.open, isFalse);
      expect(find.textContaining('45'), findsWidgets);
      await tester.pumpAndSettle();
      expect(find.byType(MobileSidebar, skipOffstage: false), findsNothing);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.textContaining('45'), findsNothing);
      final focused = FocusManager.instance.primaryFocus;
      expect(focused, isNotNull);
      expect(
        focused,
        h.container.read(mobileSidebarOpenProvider.notifier).openedFrom,
      );
      final button = focused!.context!
          .findAncestorWidgetOfExactType<KIconButton>()!;
      expect(button.tooltip, 'Menu');
      expect(
        tester.getRect(find.byElementPredicate((e) => e == focused.context)),
        menuRect,
      );
    });

    testWidgets('a menu button disposed while the sheet is open is no '
        'problem when the sheet closes', (tester) async {
      await pumpShort(tester);
      await _open(tester);
      await scrollSidebar(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(MobileSidebar),
          matching: find.text('Sleep timer'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('45'), findsWidgets);
      // The window widens to the desktop shell: every menu button goes.
      tester.view.physicalSize = const Size(1300, 800);
      await tester.pumpAndSettle();
      expect(byIconButton('Menu'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.textContaining('45'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('opening the player panel closes an open sidebar', (
      tester,
    ) async {
      final h = await pumpShort(tester);
      await _open(tester);
      expect(h.open, isTrue);
      h.container.read(nowPlayingPanelProvider.notifier).open();
      await tester.pumpAndSettle();
      expect(h.open, isFalse);
      expect(find.byType(MobileSidebar, skipOffstage: false), findsNothing);
    });
  });
}
