import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/collections/k_menu_panel.dart';
import 'package:hilody_ui/src/widgets/collections/k_menu_row.dart';
import 'package:hilody_ui/src/widgets/k_sheet_grip.dart';
import 'package:hilody_ui/src/widgets/k_sheet_stack.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

class _RouteTracker extends NavigatorObserver {
  final live = <Route<dynamic>>[];
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      live.add(route);
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      live.remove(route);
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      live.remove(route);
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null) live.remove(oldRoute);
    if (newRoute != null) live.add(newRoute);
  }
}

const _leaf = KMenuPage(
  title: 'Last',
  groups: [
    [KMenuRow(title: 'Leaf')],
  ],
);
const _sub = KMenuPage(
  title: 'Child',
  groups: [
    [KMenuRow(title: 'Next', opens: _leaf)],
  ],
);
const _root = KMenuPage(
  groups: [
    [
      KMenuRow(title: 'More', opens: _sub),
      KMenuRow(title: 'Two'),
      KMenuRow(title: 'Three'),
      KMenuRow(title: 'Four'),
    ],
  ],
);

Future<void> _open(
  WidgetTester t, {
  KMenuPage page = _root,
  bool desktop = false,
  bool reduce = false,
  bool? keyboard,
  bool rtl = false,
  _RouteTracker? tracker,
}) async {
  useWindow(t, Size(desktop ? 1300 : 400, 800));
  await t.pumpWidget(
    MaterialApp(
      navigatorObservers: [?tracker],
      theme: buildHilodyTheme(brightness: Brightness.light),
      builder: (context, app) => Directionality(
        textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
          child: app!,
        ),
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showKLayeredMenu(
              context,
              root: page,
              viaKeyboard: keyboard ?? desktop,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
}

bool _ring(WidgetTester t, String title) => t
    .widget<KFocusRing>(
      find
          .ancestor(of: find.text(title), matching: find.byType(KFocusRing))
          .first,
    )
    .visible;
Future<void> _key(WidgetTester t, LogicalKeyboardKey key) async {
  await t.sendKeyEvent(key);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Esc restores the main button even with a trailing action', (
    t,
  ) async {
    var calls = 0;
    await _open(
      t,
      desktop: true,
      page: KMenuPage(
        groups: [
          [
            KMenuRow(
              title: 'More',
              opens: _sub,
              trailing: KMenuTrailing(
                icon: KIcons.openInNew,
                tooltip: 'Reveal',
                onPressed: () => calls++,
              ),
            ),
          ],
        ],
      ),
    );
    await _key(t, LogicalKeyboardKey.enter);
    expect(find.text('Child'), findsOneWidget);
    await _key(t, LogicalKeyboardKey.escape);
    expect(_ring(t, 'More'), isTrue);
    await _key(t, LogicalKeyboardKey.enter);
    expect(calls, 0);
    expect(find.text('Child'), findsOneWidget);
  });

  testWidgets('two opens in one frame take only one Esc', (t) async {
    await _open(t, desktop: true);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await _key(t, LogicalKeyboardKey.enter);
    expect(find.text('Child'), findsOneWidget);
    expect(
      find.byIcon(KIcons.close),
      findsNothing,
      reason: 'a submenu has the back button only',
    );
    await _key(t, LogicalKeyboardKey.escape);
    expect(find.text('Child'), findsNothing);
    expect(_ring(t, 'More'), isTrue);
  });

  testWidgets('desktop tracks opener after height and width changes', (
    t,
  ) async {
    await _open(
      t,
      desktop: true,
      page: KMenuPage(
        groups: [
          [
            const KMenuRow(title: 'More', opens: _sub),
            for (var i = 0; i < 16; i++) KMenuRow(title: 'Row $i'),
          ],
        ],
      ),
    );
    await _key(t, LogicalKeyboardKey.enter);
    t.view.physicalSize = const Size(1300, 500);
    await t.pumpAndSettle();
    final panels = find.byType(KMenuPanel);
    final opener = find.widgetWithText(KMenuRowTile, 'More');
    expect(t.getRect(panels.last).top, t.getTopLeft(opener).dy);
    // Keep desktop mode but restrict the safe area so neither side fits.
    t.view.physicalSize = const Size(1200, 500);
    t.view.padding = const FakeViewPadding(left: 100, right: 100);
    await t.pumpAndSettle();
    expect(t.getRect(panels.last).right, t.getRect(panels.first).right);
    expect(
      find.ancestor(
        of: panels.last,
        matching: find.byWidgetPredicate(
          (w) => w is Material && w.elevation > 0,
        ),
      ),
      findsWidgets,
    );
  });

  testWidgets('a scrolling lazy parent keeps the submenu aligned', (t) async {
    await _open(
      t,
      desktop: true,
      page: KMenuPage(
        groups: [
          [
            const KMenuRow(title: 'More', opens: _sub),
            for (var i = 0; i < 50; i++) KMenuRow(title: 'Row $i'),
          ],
        ],
      ),
    );
    await _key(t, LogicalKeyboardKey.enter);
    final panels = find.byType(KMenuPanel);
    final opener = find.widgetWithText(KMenuRowTile, 'More');
    final before = t.getTopLeft(opener).dy;
    final scroll = t.widget<ListView>(find.byType(ListView).first).controller!;
    scroll.jumpTo(16);
    await t.pumpAndSettle();
    expect(t.getRect(panels.last).top, t.getTopLeft(opener).dy);
    expect(t.getTopLeft(opener).dy, before - 16);
  });

  testWidgets(
    'desktop restores anchor and focus after resize recycles opener',
    (t) async {
      await _open(
        t,
        desktop: true,
        keyboard: false,
        page: KMenuPage(
          groups: [
            [
              for (var i = 0; i < 60; i++)
                KMenuRow(title: 'Row $i', opens: _sub),
            ],
          ],
        ),
      );
      final panels = find.byType(KMenuPanel);
      final opener = find.widgetWithText(KMenuRowTile, 'Row 12');
      await t.tap(opener, kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      final openedTop = t.getTopLeft(opener).dy;
      expect(t.getRect(panels.last).top, openedTop);

      t.view.physicalSize = const Size(1300, 350);
      await t.pumpAndSettle();
      expect(find.text('Row 12'), findsNothing);
      expect(t.getRect(panels.last).bottom, 350);
      expect(
        t.getRect(panels.last).top,
        greaterThan(t.getRect(panels.first).top),
      );

      t.view.physicalSize = const Size(1300, 800);
      await t.pumpAndSettle();
      expect(t.getRect(panels.last).top, t.getTopLeft(opener).dy);

      await _key(t, LogicalKeyboardKey.escape);
      expect(find.text('Child'), findsNothing);
      expect(_ring(t, 'Row 12'), isTrue);
      await _key(t, LogicalKeyboardKey.enter);
      expect(find.text('Child'), findsOneWidget);
    },
  );

  testWidgets(
    'desktop restores anchor and focus after scroll recycles opener',
    (t) async {
      await _open(
        t,
        desktop: true,
        keyboard: false,
        page: KMenuPage(
          groups: [
            [
              for (var i = 0; i < 60; i++)
                KMenuRow(title: 'Row $i', opens: _sub),
            ],
          ],
        ),
      );
      final panels = find.byType(KMenuPanel);
      final opener = find.widgetWithText(KMenuRowTile, 'Row 5');
      await t.tap(opener, kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      final openedTop = t.getTopLeft(opener).dy;
      expect(t.getRect(panels.last).top, openedTop);

      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      final parentCenter = t.getCenter(panels.first);
      t.binding.handlePointerEvent(pointer.hover(parentCenter));
      t.binding.handlePointerEvent(pointer.scroll(const Offset(0, 1250)));
      await t.pumpAndSettle();
      expect(find.text('Row 5'), findsNothing);
      expect(t.getRect(panels.last).top, openedTop);

      t.binding.handlePointerEvent(pointer.scroll(const Offset(0, -1250)));
      await t.pumpAndSettle();
      expect(t.getRect(panels.last).top, t.getTopLeft(opener).dy);
      // Confirm the rebuilt tile actively drives anchor placement, not just the cached y.
      t.binding.handlePointerEvent(pointer.scroll(const Offset(0, 24)));
      await t.pumpAndSettle();
      expect(t.getTopLeft(opener).dy, openedTop - 24);
      expect(t.getRect(panels.last).top, openedTop - 24);

      await _key(t, LogicalKeyboardKey.escape);
      expect(find.text('Child'), findsNothing);
      expect(_ring(t, 'Row 5'), isTrue);
      await _key(t, LogicalKeyboardKey.enter);
      expect(find.text('Child'), findsOneWidget);
    },
  );

  testWidgets(
    'desktop keeps opener anchor and focus after inserting a row above it',
    (t) async {
      final rows = <KMenuRow>[
        const KMenuRow(title: 'More', opens: _sub),
        const KMenuRow(title: 'Run'),
        const KMenuRow(title: 'Tail'),
      ];
      await _open(t, desktop: true, page: KMenuPage(groups: [rows]));
      await _key(t, LogicalKeyboardKey.enter);
      expect(find.text('Child'), findsOneWidget);

      rows.insert(0, const KMenuRow(title: 'Inserted'));
      t.view.physicalSize = const Size(800, 800);
      await t.pumpAndSettle();
      t.view.physicalSize = const Size(1300, 800);
      await t.pumpAndSettle();

      final panels = find.byType(KMenuPanel);
      final more = find.widgetWithText(KMenuRowTile, 'More');
      final inserted = find.widgetWithText(KMenuRowTile, 'Inserted');
      final tint = Theme.of(t.element(more)).colorScheme.secondaryContainer;
      expect(find.text('Inserted'), findsOneWidget);
      expect(find.text('Child'), findsOneWidget);
      expect(t.getRect(panels.last).top, t.getTopLeft(more).dy);
      expect(
        find.descendant(
          of: more,
          matching: find.byWidgetPredicate(
            (w) => w is Material && w.color == tint,
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: inserted,
          matching: find.byWidgetPredicate(
            (w) => w is Material && w.color == tint,
          ),
        ),
        findsNothing,
      );

      await _key(t, LogicalKeyboardKey.escape);
      expect(find.text('Child'), findsNothing);
      expect(_ring(t, 'More'), isTrue);
      expect(_ring(t, 'Inserted'), isFalse);

      await _key(t, LogicalKeyboardKey.enter);
      expect(find.text('Child'), findsOneWidget);
    },
  );

  testWidgets(
    'explicit KMenuRow.key keeps opener bound after rename and shift',
    (t) async {
      final rows = <KMenuRow>[
        const KMenuRow(key: 'more-id', title: 'More', opens: _sub),
        const KMenuRow(title: 'Run'),
      ];
      await _open(t, desktop: true, page: KMenuPage(groups: [rows]));
      await _key(t, LogicalKeyboardKey.enter);
      expect(find.text('Child'), findsOneWidget);

      rows[0] = const KMenuRow(key: 'more-id', title: 'Renamed', opens: _sub);
      rows.insert(0, const KMenuRow(title: 'Inserted'));
      t.view.physicalSize = const Size(800, 800);
      await t.pumpAndSettle();
      t.view.physicalSize = const Size(1300, 800);
      await t.pumpAndSettle();

      final panels = find.byType(KMenuPanel);
      final renamed = find.widgetWithText(KMenuRowTile, 'Renamed');
      expect(find.text('Child'), findsOneWidget);
      expect(t.getRect(panels.last).top, t.getTopLeft(renamed).dy);

      await _key(t, LogicalKeyboardKey.escape);
      expect(find.text('Child'), findsNothing);
      expect(_ring(t, 'Renamed'), isTrue);
      await _key(t, LogicalKeyboardKey.enter);
      expect(find.text('Child'), findsOneWidget);
    },
  );

  testWidgets(
    'removing the opener row while its child is open closes the child and focuses the menu',
    (t) async {
      final rows = <KMenuRow>[
        const KMenuRow(title: 'More', opens: _sub),
        const KMenuRow(title: 'Run'),
        const KMenuRow(title: 'Tail'),
      ];
      await _open(t, desktop: true, page: KMenuPage(groups: [rows]));
      await _key(t, LogicalKeyboardKey.enter);
      expect(find.text('Child'), findsOneWidget);

      rows.removeAt(0);
      t.view.physicalSize = const Size(800, 800);
      await t.pumpAndSettle();
      t.view.physicalSize = const Size(1300, 800);
      await t.pumpAndSettle();

      expect(find.text('More'), findsNothing);
      expect(find.text('Child'), findsNothing);
      expect(find.byType(Dialog), findsOneWidget);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'KLayeredMenu');
      expect(_ring(t, 'Run'), isFalse);

      await _key(t, LogicalKeyboardKey.arrowDown);
      expect(_ring(t, 'Run'), isTrue);
      await _key(t, LogicalKeyboardKey.escape);
      expect(find.byType(Dialog), findsNothing);
    },
  );

  testWidgets(
    'Esc scrolls a mounted off-screen opener back into view and focuses it',
    (t) async {
      await _open(
        t,
        desktop: true,
        keyboard: false,
        page: KMenuPage(
          groups: [
            [
              for (var i = 0; i < 60; i++)
                KMenuRow(title: 'Row $i', opens: _sub),
            ],
          ],
        ),
      );
      final panels = find.byType(KMenuPanel);
      final opener = find.widgetWithText(KMenuRowTile, 'Row 5');
      await t.tap(opener, kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();

      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      final parentCenter = t.getCenter(panels.first);
      t.binding.handlePointerEvent(pointer.hover(parentCenter));
      t.binding.handlePointerEvent(pointer.scroll(const Offset(0, 350)));
      await t.pumpAndSettle();
      // Still mounted in cacheExtent, but scrolled above the visible viewport.
      final cachedOpener = find.widgetWithText(
        KMenuRowTile,
        'Row 5',
        skipOffstage: false,
      );
      expect(cachedOpener, findsOneWidget);
      expect(opener, findsNothing);
      expect(
        t.getRect(cachedOpener).bottom,
        lessThanOrEqualTo(t.getRect(panels.first).top),
      );

      await _key(t, LogicalKeyboardKey.escape);
      expect(find.text('Child'), findsNothing);
      final panelRect = t.getRect(panels.first);
      final rowRect = t.getRect(opener);
      expect(rowRect.top, greaterThanOrEqualTo(panelRect.top));
      expect(rowRect.bottom, lessThanOrEqualTo(panelRect.bottom));
      expect(_ring(t, 'Row 5'), isTrue);

      await _key(t, LogicalKeyboardKey.enter);
      expect(find.text('Child'), findsOneWidget);
    },
  );

  testWidgets('Esc scrolls a recycled opener back into view and focuses it', (
    t,
  ) async {
    await _open(
      t,
      desktop: true,
      keyboard: false,
      page: KMenuPage(
        groups: [
          [for (var i = 0; i < 60; i++) KMenuRow(title: 'Row $i', opens: _sub)],
        ],
      ),
    );
    final panels = find.byType(KMenuPanel);
    final opener = find.widgetWithText(KMenuRowTile, 'Row 5');
    await t.tap(opener, kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();

    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    final parentCenter = t.getCenter(panels.first);
    t.binding.handlePointerEvent(pointer.hover(parentCenter));
    t.binding.handlePointerEvent(pointer.scroll(const Offset(0, 1250)));
    await t.pumpAndSettle();
    expect(find.text('Row 5'), findsNothing);

    await _key(t, LogicalKeyboardKey.escape);
    expect(find.text('Child'), findsNothing);
    expect(opener, findsOneWidget);
    final panelRect = t.getRect(panels.first);
    final rowRect = t.getRect(opener);
    expect(rowRect.top, greaterThanOrEqualTo(panelRect.top));
    expect(rowRect.bottom, lessThanOrEqualTo(panelRect.bottom));
    expect(_ring(t, 'Row 5'), isTrue);

    await _key(t, LogicalKeyboardKey.enter);
    expect(find.text('Child'), findsOneWidget);
  });

  testWidgets(
    'Esc jumps immediately to a recycled opener with reduced motion',
    (t) async {
      await _open(
        t,
        desktop: true,
        reduce: true,
        keyboard: false,
        page: KMenuPage(
          groups: [
            [
              for (var i = 0; i < 60; i++)
                KMenuRow(title: 'Row $i', opens: _sub),
            ],
          ],
        ),
      );
      final panels = find.byType(KMenuPanel);
      final opener = find.widgetWithText(KMenuRowTile, 'Row 5');
      await t.tap(opener, kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();

      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      final parentCenter = t.getCenter(panels.first);
      t.binding.handlePointerEvent(pointer.hover(parentCenter));
      t.binding.handlePointerEvent(pointer.scroll(const Offset(0, 1250)));
      await t.pumpAndSettle();
      expect(find.text('Row 5'), findsNothing);

      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      await t.pump();
      await t.pump();
      expect(find.text('Child'), findsNothing);
      expect(opener, findsOneWidget);
      final panelRect = t.getRect(panels.first);
      final rowRect = t.getRect(opener);
      expect(rowRect.top, greaterThanOrEqualTo(panelRect.top));
      expect(rowRect.bottom, lessThanOrEqualTo(panelRect.bottom));
      expect(_ring(t, 'Row 5'), isTrue);

      await _key(t, LogicalKeyboardKey.enter);
      expect(find.text('Child'), findsOneWidget);
    },
  );

  for (final distance in [210.0, 100.0]) {
    testWidgets(
      'sheet recovers when form factor changes mid-drag ($distance dp)',
      (t) async {
        var fourTaps = 0;
        await _open(
          t,
          page: KMenuPage(
            groups: [
              [
                const KMenuRow(title: 'More', opens: _sub),
                const KMenuRow(title: 'Two'),
                const KMenuRow(title: 'Three'),
                KMenuRow(title: 'Four', onTap: () => fourTaps++),
              ],
            ],
          ),
        );
        final sheet = find.byType(BottomSheet);
        final grip = t.getRect(sheet).topCenter + const Offset(0, 12);
        final drag = await t.startGesture(grip);
        await drag.moveBy(const Offset(0, 25));
        await drag.moveBy(Offset(0, distance));
        await t.pump();

        t.view.physicalSize = const Size(1300, 800);
        await t.pumpAndSettle();
        await drag.up();
        await t.pumpAndSettle();

        t.view.physicalSize = const Size(800, 800);
        await t.pumpAndSettle();

        final route = ModalRoute.of(t.element(find.text('Four')))!;
        expect(route.animation!.value, 1.0);
        expect(t.getRect(find.text('Four')).bottom, lessThanOrEqualTo(800));
        expect(find.text('Four').hitTestable(), findsOneWidget);

        await t.tap(find.text('Four'));
        await t.pumpAndSettle();
        expect(fourTaps, 1);
        expect(find.byType(BottomSheet), findsNothing);
      },
    );
  }

  testWidgets('two open levels follow desktop to mobile and back', (t) async {
    final tracker = _RouteTracker();
    await _open(t, desktop: true, tracker: tracker);
    final desktopRouteCount = tracker.live.length;
    await _key(t, LogicalKeyboardKey.enter);
    await _key(t, LogicalKeyboardKey.enter);
    // Desktop opens no extra routes for submenus.
    expect(tracker.live.length, desktopRouteCount);

    final panels = find.byType(KMenuPanel);
    t.view.physicalSize = const Size(800, 800);
    await t.pumpAndSettle();
    // On mobile, level 1 and level 2 become their own stacked BottomSheet routes.
    expect(find.byType(BottomSheet), findsNWidgets(3));
    expect(tracker.live.length, desktopRouteCount + 2);
    expect(find.byType(Dialog), findsNothing);
    final l0Opacity = t.widget<Opacity>(
      find
          .ancestor(
            of: find.byType(BottomSheet).at(0),
            matching: find.byType(Opacity),
          )
          .first,
    );
    expect(l0Opacity.opacity, 0.0);
    final l1Rect = t.getRect(find.byType(BottomSheet).at(1));
    final l2Rect = t.getRect(find.byType(BottomSheet).at(2));
    expect(l1Rect.top, closeTo(l2Rect.top - KModal.sheetPeekHeight, 1.0));
    expect(t.getSize(find.widgetWithText(InkWell, 'Last')).height, 48);
    expect(find.text('Leaf').hitTestable(), findsOneWidget);

    t.view.physicalSize = const Size(1400, 800);
    await t.pumpAndSettle();
    // Switching back to desktop removes the stacked sub-routes cleanly.
    expect(tracker.live.length, desktopRouteCount);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(Dialog), findsOneWidget);
    expect(t.getSize(find.widgetWithText(InkWell, 'Last')).height, 40);
    expect(t.getRect(panels.at(1)).left, t.getRect(panels.first).right + 8);
    expect(t.getRect(panels.last).right, t.getRect(panels.at(1)).left - 8);
    expect(
      t.getRect(panels.last).top,
      t.getTopLeft(find.widgetWithText(KMenuRowTile, 'Next')).dy,
    );
    expect(find.text('Leaf').hitTestable(), findsOneWidget);
    await _key(t, LogicalKeyboardKey.escape);
    expect(_ring(t, 'Next'), isTrue);
  });

  testWidgets('RTL opens left then flips right', (t) async {
    await _open(t, desktop: true, rtl: true);
    final panels = find.byType(KMenuPanel);
    await _key(t, LogicalKeyboardKey.enter);
    expect(t.getRect(panels.last).right, t.getRect(panels.first).left - 8);
    await _key(t, LogicalKeyboardKey.enter);
    expect(t.getRect(panels.last).left, t.getRect(panels.at(1)).right + 8);
  });

  testWidgets('mouse back leaves no ring and keyboard back shows it', (
    t,
  ) async {
    final previous = FocusManager.instance.highlightStrategy;
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(() => FocusManager.instance.highlightStrategy = previous);
    await _open(t, desktop: true, keyboard: false);
    for (final label in ['More', 'Child']) {
      await t.tap(find.text(label), kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
    }
    expect(_ring(t, 'More'), isFalse);
    await _key(t, LogicalKeyboardKey.arrowDown);
    await _key(t, LogicalKeyboardKey.enter);
    await _key(t, LogicalKeyboardKey.escape);
    expect(_ring(t, 'More'), isTrue);
  });

  testWidgets('keyboard open then mouse back leaves no ring', (t) async {
    final previous = FocusManager.instance.highlightStrategy;
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(() => FocusManager.instance.highlightStrategy = previous);
    await _open(t, desktop: true);
    await _key(t, LogicalKeyboardKey.enter);
    await t.tap(find.text('Child'), kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    expect(find.text('Next'), findsNothing);
    expect(_ring(t, 'More'), isFalse);
  });

  testWidgets('desktop menu is its own semantics route', (t) async {
    bool scopes(Widget w) => w is Semantics && w.properties.scopesRoute == true;
    await _open(t, desktop: true);
    expect(
      find.ancestor(
        of: find.text('More'),
        matching: find.byWidgetPredicate(scopes),
      ),
      findsOneWidget,
    );
  });

  testWidgets('desktop parent switches branch in one click', (t) async {
    await _open(
      t,
      desktop: true,
      page: const KMenuPage(
        groups: [
          [
            KMenuRow(title: 'More', opens: _sub),
            KMenuRow(title: 'Other', opens: _leaf),
          ],
        ],
      ),
    );
    await _key(t, LogicalKeyboardKey.enter);
    await t.tap(find.text('Other'));
    await t.pumpAndSettle();
    expect(find.text('Child'), findsNothing);
    expect(find.text('Last'), findsOneWidget);
  });

  testWidgets('desktop parent runs an action while a child is open', (t) async {
    var calls = 0;
    await _open(
      t,
      desktop: true,
      page: KMenuPage(
        groups: [
          [
            const KMenuRow(title: 'More', opens: _sub),
            KMenuRow(title: 'Run', onTap: () => calls++),
          ],
        ],
      ),
    );
    await _key(t, LogicalKeyboardKey.enter);
    await t.tap(find.text('Run'), kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    expect(calls, 1);
    expect(find.byType(Dialog), findsNothing);
  });

  test('rows sharing a sub-page and title need their own key', () {
    const dup = KMenuPage(
      title: 'Dup',
      groups: [
        [
          KMenuRow(title: 'Same', opens: _leaf),
          KMenuRow(title: 'Same', opens: _leaf),
        ],
      ],
    );
    const keyed = KMenuPage(
      title: 'Keyed',
      groups: [
        [
          KMenuRow(title: 'Same', opens: _leaf, key: 'a'),
          KMenuRow(title: 'Same', opens: _leaf, key: 'b'),
        ],
      ],
    );
    expect(menuRowIdsUnique(dup), isFalse);
    expect(menuRowIdsUnique(keyed), isTrue);
    expect(menuRowIdsUnique(_root), isTrue);
  });

  testWidgets('desktop outside click closes every level', (t) async {
    await _open(t, desktop: true);
    await _key(t, LogicalKeyboardKey.enter);
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('keyboard back header has a focus ring', (t) async {
    await _open(t, desktop: true);
    await _key(t, LogicalKeyboardKey.enter);
    await _key(t, LogicalKeyboardKey.tab);
    expect(
      Focus.of(t.element(find.text('Child'))).hasPrimaryFocus,
      isTrue,
      reason: FocusManager.instance.primaryFocus.toString(),
    );
    expect(_ring(t, 'Child'), isTrue);
  });

  testWidgets(
    'mobile sub-page pushes stacked route, recedes parent, excludes semantics, and retreats on Back/peek tap',
    (t) async {
      final handle = t.ensureSemantics();
      try {
        final tracker = _RouteTracker();
        await _open(t, tracker: tracker);
        final rootCount = tracker.live.length;
        final sheets = find.byType(BottomSheet);
        final before = t.getRect(sheets.first);
        final parentFocus = Focus.of(t.element(find.text('More')));

        await t.tap(find.text('More'));
        await t.pumpAndSettle();

        // Test 1: exactly +1 route, scale 0.9, parent top = child top - 24.
        expect(tracker.live.length, rootCount + 1);
        expect(sheets, findsNWidgets(2));
        final parentRect = t.getRect(sheets.first);
        final childRect = t.getRect(sheets.last);
        expect(
          parentRect.width,
          closeTo(before.width * KModal.sheetRecedeScale, 0.5),
        );
        expect(
          parentRect.top,
          closeTo(childRect.top - KModal.sheetPeekHeight, 1.0),
        );
        // Test 2: shorter child is shorter than parent (not forced to match).
        expect(childRect.height, lessThan(before.height));
        expect(parentFocus.canRequestFocus, isFalse);
        // Test 10: parent rows excluded from semantics while child is open.
        expect(
          find.semantics.byPredicate(
            (node) => node.getSemanticsData().label == 'More',
          ),
          findsNothing,
        );
        // Parent fill blends to surfaceContainerHigh.
        final scheme = Theme.of(t.element(sheets.first)).colorScheme;
        expect(
          find.descendant(
            of: sheets.first,
            matching: find.byWidgetPredicate(
              (w) =>
                  w is ColoredBox &&
                  w.color == KModal.sheetRecedeSurface(scheme),
            ),
          ),
          findsOneWidget,
        );

        // Test 7: Level 2 fades level 0 to opacity 0 while level 1 recedes.
        await t.tap(find.text('Next'));
        await t.pumpAndSettle();
        expect(tracker.live.length, rootCount + 2);
        expect(sheets, findsNWidgets(3));
        final l0Opacity = t.widget<Opacity>(
          find.ancestor(of: sheets.at(0), matching: find.byType(Opacity)).first,
        );
        expect(l0Opacity.opacity, 0.0);
        final l1Rect = t.getRect(sheets.at(1));
        final l2Rect = t.getRect(sheets.at(2));
        expect(l1Rect.width, closeTo(400 * KModal.sheetRecedeScale, 0.5));
        expect(l1Rect.top, closeTo(l2Rect.top - KModal.sheetPeekHeight, 1.0));

        // Test 3: system Back pops only level 2.
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(tracker.live.length, rootCount + 1);
        expect(find.text('Last'), findsNothing);
        expect(find.text('Next').hitTestable(), findsOneWidget);

        // Test 4: tapping the 24 dp peek strip of parent closes only child.
        final recededParent = t.getRect(sheets.first);
        await t.tapAt(Offset(recededParent.center.dx, recededParent.top + 12));
        await t.pumpAndSettle();
        expect(tracker.live.length, rootCount);
        expect(find.text('Child'), findsNothing);
        expect(find.text('More').hitTestable(), findsOneWidget);
        expect(parentFocus.canRequestFocus, isTrue);
        final restored = t.getRect(sheets.first);
        expect(restored.width, closeTo(before.width, 0.5));
        expect(restored.top, closeTo(before.top, 0.5));

        // Test 4b: tapping upper area above sheets also closes only child.
        await t.tap(find.text('More'));
        await t.pumpAndSettle();
        expect(sheets, findsNWidgets(2));
        await t.tapAt(const Offset(200, 40));
        await t.pumpAndSettle();
        expect(sheets, findsOneWidget);
        expect(find.text('Child'), findsNothing);
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets(
    'reduced motion settles child and receded parent in a single pump',
    (t) async {
      await _open(
        t,
        reduce: true,
        page: const KMenuPage(
          groups: [
            [KMenuRow(title: 'Small', opens: _root)],
          ],
        ),
      );
      final sheets = find.byType(BottomSheet);
      final parentBefore = t.getRect(sheets.first);
      await t.tap(find.text('Small'));
      await t.pump();

      expect(sheets, findsNWidgets(2));
      final parentAfter = t.getRect(sheets.first);
      final childAfter = t.getRect(sheets.last);
      expect(childAfter.height, greaterThan(parentBefore.height));
      expect(
        parentAfter.width,
        closeTo(parentBefore.width * KModal.sheetRecedeScale, 0.5),
      );
      expect(
        parentAfter.top,
        closeTo(childAfter.top - KModal.sheetPeekHeight, 1.0),
      );
      expect(find.text('Four').hitTestable(), findsOneWidget);
    },
  );

  testWidgets(
    '11-R05 popping disposes only the child controller before closing',
    (t) async {
      await _open(t);
      ScrollController controller() =>
          t.widget<ListView>(find.byType(ListView).last).controller!;
      final root = controller();
      await t.tap(find.text('More'));
      await t.pumpAndSettle();
      final child = controller();
      await t.tap(find.text('Child'));
      await t.pumpAndSettle();
      expect(controller(), same(root));
      expect(root.hasClients, isTrue);
      expect(() => child.addListener(() {}), throwsFlutterError);
    },
  );

  testWidgets(
    'desktop opens right, then left near edge, arrows and Esc restore focus',
    (t) async {
      await _open(t, desktop: true);
      Rect panel() => t.getRect(find.byType(KMenuPanel).last);
      String? focused() => FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<KMenuRowTile>()
          ?.row
          .title;
      Future<void> key(LogicalKeyboardKey key) async {
        await t.sendKeyEvent(key);
        await t.pumpAndSettle();
      }

      final root = panel();
      final row = find.widgetWithText(KMenuRowTile, 'More');
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: t.getCenter(row));
      addTearDown(mouse.removePointer);
      await t.pumpAndSettle();
      expect(find.text('Child'), findsNothing);
      await key(LogicalKeyboardKey.arrowRight);
      final right = panel();
      expect(right.width, 300);
      expect(right.left, root.right + 8);
      expect(right.top, t.getTopLeft(row).dy);
      final tint = Theme.of(t.element(row)).colorScheme.secondaryContainer;
      expect(
        find.descendant(
          of: row,
          matching: find.byWidgetPredicate(
            (w) => w is Material && w.color == tint,
          ),
        ),
        findsOneWidget,
      );
      expect(focused(), 'Next');
      await key(LogicalKeyboardKey.enter);
      expect(panel().right, right.left - 8);
      expect(focused(), 'Leaf');
      await key(LogicalKeyboardKey.arrowLeft);
      expect(focused(), 'Next');
      await key(LogicalKeyboardKey.escape);
      expect(focused(), 'More');
      await key(LogicalKeyboardKey.escape);
      expect(find.byType(Dialog), findsNothing);
    },
  );

  testWidgets('desktop lifts a long submenu at the bottom edge', (t) async {
    await _open(
      t,
      desktop: true,
      page: KMenuPage(
        groups: [
          [
            KMenuRow(
              title: 'More',
              opens: KMenuPage(
                title: 'Long',
                groups: [
                  [for (var i = 0; i < 25; i++) KMenuRow(title: 'Item $i')],
                ],
              ),
            ),
          ],
        ],
      ),
    );
    await t.tap(find.text('More'));
    await t.pumpAndSettle();
    final child = t.getRect(find.byType(KMenuPanel).last);
    expect(child.bottom, 800);
    expect(child.top, lessThan(t.getTopLeft(find.text('More')).dy));
    await t.tap(find.text('Long'));
    await t.pumpAndSettle();
    expect(find.text('Item 0'), findsNothing);
  });

  for (final chip in [true, false]) {
    testWidgets(
      '11-05 secondary ${chip ? "chip" : "button"} wins over navigation',
      (t) async {
        final calls = <String>[];
        await _open(
          t,
          page: KMenuPage(
            groups: [
              [
                KMenuRow(
                  title: 'More',
                  opens: _sub,
                  chips: [
                    KMenuChip(label: 'Chip', onTap: () => calls.add('chip')),
                  ],
                  trailing: KMenuTrailing(
                    icon: KIcons.openInNew,
                    tooltip: 'Reveal',
                    onPressed: () => calls.add('button'),
                  ),
                ),
              ],
            ],
          ),
        );
        await t.tap(chip ? find.text('Chip') : find.byIcon(KIcons.openInNew));
        await t.pumpAndSettle();
        expect(calls, [chip ? 'chip' : 'button']);
        expect(find.byType(BottomSheet), findsNothing);
      },
    );
  }

  testWidgets(
    'child sub-sheet has own grip, transparent barrier, bottom inset, and ceiling cap',
    (t) async {
      t.view.padding = const FakeViewPadding(top: 24, bottom: 32);
      t.view.viewPadding = const FakeViewPadding(top: 24, bottom: 32);
      addTearDown(() {
        t.view.resetPadding();
        t.view.resetViewPadding();
      });
      final longSub = KMenuPage(
        title: 'Long',
        groups: [
          [for (var i = 0; i < 40; i++) KMenuRow(title: 'Sub $i')],
        ],
      );
      await _open(
        t,
        page: KMenuPage(
          groups: [
            [
              KMenuRow(title: 'More', opens: _sub),
              KMenuRow(title: 'Many', opens: longSub),
            ],
          ],
        ),
      );
      await t.tap(find.text('More'));
      await t.pumpAndSettle();

      final sheets = find.byType(BottomSheet);
      expect(sheets, findsNWidgets(2));
      expect(
        find.descendant(of: sheets.last, matching: find.byType(KSheetGrip)),
        findsOneWidget,
      );
      // Test 9: child route barrier has alpha 0 while parent retains light scrim.
      final barriers = t
          .widgetList<ModalBarrier>(find.byType(ModalBarrier))
          .toList();
      expect(barriers.last.color?.a ?? 0, 0);
      final parentBarrier = barriers[barriers.length - 2];
      expect(parentBarrier.color?.a ?? 0, closeTo(KModalScrim.light, 0.01));

      final childSheetRect = t.getRect(sheets.last);
      final childPanel = find.byType(KMenuPanel).last;
      expect(
        t.getRect(childPanel).bottom,
        childSheetRect.bottom - 32 - KSpace.x6,
      );

      // Pop short child and open tall child to verify ceiling = screen - topInset - 30.
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.text('Many'));
      await t.pumpAndSettle();
      final tallRect = t.getRect(sheets.last);
      const ceiling =
          800 - 24 - KModal.sheetStatusBarGap - KModal.sheetPeekHeight;
      expect(tallRect.height, lessThanOrEqualTo(ceiling + 0.5));
      expect(
        tallRect.top,
        greaterThanOrEqualTo(
          24 + KModal.sheetStatusBarGap + KModal.sheetPeekHeight - 0.5,
        ),
      );
    },
  );

  testWidgets(
    'dragging child past threshold closes only child; small drag snaps back with parent receded',
    (t) async {
      await _open(t);
      final sheets = find.byType(BottomSheet);
      final before = t.getRect(sheets.first);
      await t.tap(find.text('More'));
      await t.pumpAndSettle();
      expect(sheets, findsNWidgets(2));

      // Small drag on child grip: snaps back and parent remains receded.
      final childGrip = find.descendant(
        of: sheets.last,
        matching: find.byType(KSheetGrip),
      );
      await t.dragFrom(t.getCenter(childGrip), const Offset(0, 20));
      await t.pumpAndSettle();
      expect(sheets, findsNWidgets(2));
      expect(
        t.getRect(sheets.first).width,
        closeTo(before.width * KModal.sheetRecedeScale, 0.5),
      );

      // Drag / fling child grip past threshold: closes ONLY child; parent restores.
      await t.flingFrom(t.getCenter(childGrip), const Offset(0, 300), 1000);
      await t.pumpAndSettle();
      expect(sheets, findsOneWidget);
      expect(find.text('Child'), findsNothing);
      expect(find.text('More').hitTestable(), findsOneWidget);
      expect(t.getRect(sheets.first).width, closeTo(before.width, 0.5));
      expect(t.getRect(sheets.first).top, closeTo(before.top, 0.5));
    },
  );

  testWidgets(
    'choosing an action in a child starts closing all menu routes in one frame and runs effect once (11-03)',
    (t) async {
      final tracker = _RouteTracker();
      var childCalls = 0;
      var parentCalls = 0;
      await _open(
        t,
        tracker: tracker,
        page: KMenuPage(
          groups: [
            [
              KMenuRow(
                title: 'More',
                opens: KMenuPage(
                  title: 'Child',
                  groups: [
                    [KMenuRow(title: 'Do', onTap: () => childCalls++)],
                  ],
                ),
              ),
              KMenuRow(title: 'RootAct', onTap: () => parentCalls++),
            ],
          ],
        ),
      );
      final baseCount = tracker.live.length - 1;
      await t.tap(find.text('More'));
      await t.pumpAndSettle();
      expect(tracker.live.length, baseCount + 2);

      final rootRoute =
          ModalRoute.of(t.element(find.text('More')))! as KStackedSheetRoute;
      final childRoute =
          ModalRoute.of(t.element(find.text('Do')))! as KStackedSheetRoute;

      // Overlapping activation: invoke parent and child in the exact same frame.
      final parentTap = t
          .widget<InkWell>(find.widgetWithText(InkWell, 'RootAct'))
          .onTap!;
      final childTap = t
          .widget<InkWell>(find.widgetWithText(InkWell, 'Do'))
          .onTap!;
      parentTap();
      childTap();
      childTap();

      // Both routes must already be reversing in the same frame!
      expect(childRoute.animation!.status, AnimationStatus.reverse);
      expect(rootRoute.animation!.status, AnimationStatus.reverse);
      await t.pumpAndSettle();

      expect(childCalls + parentCalls, 1);
      expect(childCalls, 1);
      expect(find.byType(BottomSheet), findsNothing);
      expect(tracker.live.length, baseCount);
    },
  );

  testWidgets(
    'C2: runOver blocks competing ordinary and submenu activations in the same frame',
    (t) async {
      final tracker = _RouteTracker();
      var ordinaryCalls = 0;
      late BuildContext hostContext;
      await _open(
        t,
        tracker: tracker,
        page: KMenuPage(
          header: Builder(
            builder: (ctx) {
              hostContext = ctx;
              return const Text('Head');
            },
          ),
          groups: [
            [
              KMenuRow(
                title: 'Over',
                onRunOver: () => showKSheet<bool>(
                  hostContext,
                  stacked: true,
                  builder: (_) => const SizedBox(
                    height: 160,
                    child: Center(child: Text('OverSheet')),
                  ),
                ).then((v) => v ?? false),
              ),
              KMenuRow(title: 'Other', onTap: () => ordinaryCalls++),
              const KMenuRow(title: 'More', opens: _sub),
            ],
          ],
        ),
      );
      final rootCount = tracker.live.length;

      final overTap = t
          .widget<InkWell>(find.widgetWithText(InkWell, 'Over'))
          .onTap!;
      final otherTap = t
          .widget<InkWell>(find.widgetWithText(InkWell, 'Other'))
          .onTap!;
      final moreTap = t
          .widget<InkWell>(find.widgetWithText(InkWell, 'More'))
          .onTap!;

      // Invoke runOver followed immediately by ordinary action and submenu open
      // in the same frame with no pump.
      overTap();
      otherTap();
      moreTap();
      await t.pumpAndSettle();

      // Only OverSheet opened; Other never ran; More never pushed above OverSheet.
      expect(ordinaryCalls, 0);
      expect(find.text('OverSheet'), findsOneWidget);
      expect(find.text('Child'), findsNothing);
      expect(tracker.live.length, rootCount + 1);

      // Back from OverSheet returns to the still-open menu (no deferred close).
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('OverSheet'), findsNothing);
      expect(find.text('Other').hitTestable(), findsOneWidget);
      expect(tracker.live.length, rootCount);

      // Re-opening and resolving runOver to true still closes the menu.
      await t.tap(find.text('Over'));
      await t.pumpAndSettle();
      expect(find.text('OverSheet'), findsOneWidget);
      Navigator.of(hostContext, rootNavigator: true).pop(true);
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(tracker.live.length, rootCount - 1);
    },
  );

  testWidgets(
    'C2: Alt+Enter header shortcut respects runOver guard in same frame and while pending with keyboard focus',
    (t) async {
      var headerCalls = 0;
      Completer<bool>? pendingRun;
      await _open(
        t,
        keyboard: true,
        page: KMenuPage(
          header: const Text('Head'),
          onHeaderTap: (_) => headerCalls++,
          groups: [
            [
              KMenuRow(
                title: 'Over',
                onRunOver: () {
                  pendingRun = Completer<bool>();
                  return pendingRun!.future;
                },
              ),
            ],
          ],
        ),
      );

      final shortcuts = t.widget<CallbackShortcuts>(
        find
            .ancestor(
              of: find.text('Head'),
              matching: find.byType(CallbackShortcuts),
            )
            .first,
      );
      expect(shortcuts.bindings.length, 1);
      final altEnterBinding = shortcuts.bindings.values.single;
      final overTap = t
          .widget<InkWell>(find.widgetWithText(InkWell, 'Over'))
          .onTap!;

      // Same-frame race: runOver starts and captured Alt+Enter fires before pump.
      overTap();
      altEnterBinding();
      await t.pump();
      expect(headerCalls, 0);

      // While runOver future stays pending and menu still holds keyboard focus,
      // real Alt+Enter key press is also blocked.
      await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await t.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await t.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await t.pump();
      expect(headerCalls, 0);

      // Once runOver resolves to false, Alt+Enter works again.
      pendingRun!.complete(false);
      await t.pumpAndSettle();
      await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await t.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await t.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await t.pump();
      expect(headerCalls, 1);
    },
  );

  testWidgets(
    'C3: external removeRoute on intermediate sub-sheet cleans descendants and keeps root usable',
    (t) async {
      final tracker = _RouteTracker();
      var rootActCalls = 0;
      const grandChild = KMenuPage(
        title: 'GrandChild',
        groups: [
          [KMenuRow(title: 'Leaf')],
        ],
      );
      const midChild = KMenuPage(
        title: 'MidChild',
        groups: [
          [KMenuRow(title: 'Deeper', opens: grandChild)],
        ],
      );
      await _open(
        t,
        tracker: tracker,
        page: KMenuPage(
          groups: [
            [
              const KMenuRow(title: 'More', opens: midChild),
              KMenuRow(title: 'RootAct', onTap: () => rootActCalls++),
            ],
          ],
        ),
      );
      final rootCount = tracker.live.length;
      await t.tap(find.text('More'));
      await t.pumpAndSettle();
      final routeMid = ModalRoute.of(t.element(find.text('Deeper')))!;

      await t.tap(find.text('Deeper'));
      await t.pumpAndSettle();
      expect(tracker.live.length, rootCount + 2);

      // Externally remove the intermediate sub-sheet route (skips didPop).
      final nav = Navigator.of(
        t.element(find.text('RootAct', skipOffstage: false)),
        rootNavigator: true,
      );
      nav.removeRoute(routeMid);
      await t.pumpAndSettle();

      expect(t.takeException(), isNull);
      expect(find.text('MidChild'), findsNothing);
      expect(find.text('GrandChild'), findsNothing);
      expect(tracker.live.length, rootCount);

      // Widening to desktop must not resurrect removed levels.
      t.view.physicalSize = const Size(1400, 900);
      await t.pumpAndSettle();
      expect(find.text('MidChild'), findsNothing);
      expect(find.text('GrandChild'), findsNothing);

      // Narrow back to mobile and verify fresh root action works.
      t.view.physicalSize = const Size(400, 800);
      await t.pumpAndSettle();
      await t.tap(find.text('RootAct'));
      await t.pumpAndSettle();
      expect(rootActCalls, 1);
      expect(find.byType(BottomSheet), findsNothing);
    },
  );

  testWidgets(
    'C3: replacing a sub-sheet with an external route reconciles stack once popped',
    (t) async {
      final tracker = _RouteTracker();
      var rootActCalls = 0;
      await _open(
        t,
        tracker: tracker,
        page: KMenuPage(
          groups: [
            [
              const KMenuRow(title: 'More', opens: _sub),
              KMenuRow(title: 'RootAct', onTap: () => rootActCalls++),
            ],
          ],
        ),
      );
      final rootCount = tracker.live.length;
      await t.tap(find.text('More'));
      await t.pumpAndSettle();
      final subRoute = ModalRoute.of(t.element(find.text('Next')))!;

      final nav = Navigator.of(
        t.element(find.text('RootAct', skipOffstage: false)),
        rootNavigator: true,
      );
      nav.replace(
        oldRoute: subRoute,
        newRoute: MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('External')),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('External'), findsOneWidget);

      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(tracker.live.length, rootCount);

      await t.tap(find.text('RootAct'));
      await t.pumpAndSettle();
      expect(rootActCalls, 1);
    },
  );

  testWidgets(
    'mobile prune closes stacked child route when opener row disappears',
    (t) async {
      final tracker = _RouteTracker();
      final rows = <KMenuRow>[
        const KMenuRow(title: 'More', opens: _sub),
        const KMenuRow(title: 'Keep'),
      ];
      await _open(
        t,
        tracker: tracker,
        page: KMenuPage(groups: [rows]),
      );
      final rootCount = tracker.live.length;
      await t.tap(find.text('More'));
      await t.pumpAndSettle();
      expect(tracker.live.length, rootCount + 1);
      expect(find.byType(BottomSheet), findsNWidgets(2));

      // Remove opener and trigger a rebuild of the root panel (matching a live
      // menu mutation while the stacked sub-sheet is open).
      rows.removeAt(0);
      t.element(find.byType(KMenuPanel).first).markNeedsBuild();
      await t.pumpAndSettle();

      expect(tracker.live.length, rootCount);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.text('Child'), findsNothing);
      expect(find.text('Keep').hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'C4/m2: depth-2 opener disappearing prunes only level 2 and keeps level 1 usable',
    (t) async {
      final tracker = _RouteTracker();
      var level1ActCalls = 0;
      const level2 = KMenuPage(
        title: 'Level2',
        groups: [
          [KMenuRow(title: 'Leaf2')],
        ],
      );
      final level1Rows = <KMenuRow>[
        const KMenuRow(title: 'Open2', opens: level2),
        KMenuRow(title: 'Stay1', onTap: () => level1ActCalls++),
      ];
      final level1 = KMenuPage(title: 'Level1', groups: [level1Rows]);
      await _open(
        t,
        tracker: tracker,
        page: KMenuPage(
          groups: [
            [KMenuRow(title: 'Open1', opens: level1)],
          ],
        ),
      );
      final rootCount = tracker.live.length;

      await t.tap(find.text('Open1'));
      await t.pumpAndSettle();
      await t.tap(find.text('Open2'));
      await t.pumpAndSettle();
      expect(tracker.live.length, rootCount + 2);
      expect(find.byType(BottomSheet), findsNWidgets(3));

      // Level 1 panel must know its openRowId while Level 2 is open.
      final level1PanelFinder = find.byType(KMenuPanel).at(1);
      expect(t.widget<KMenuPanel>(level1PanelFinder).openRowId, isNotNull);

      // Remove Level 2's opener from Level 1 and mark ONLY Level 1's panel dirty.
      level1Rows.removeAt(0);
      t.element(level1PanelFinder).markNeedsBuild();
      await t.pumpAndSettle();

      // Only Level 2 closes; Level 1 remains open and usable.
      expect(tracker.live.length, rootCount + 1);
      expect(find.byType(BottomSheet), findsNWidgets(2));
      expect(find.text('Level2'), findsNothing);
      expect(find.text('Level1'), findsOneWidget);
      expect(t.widget<KMenuPanel>(level1PanelFinder).openRowId, isNull);

      await t.tap(find.text('Stay1'));
      await t.pumpAndSettle();
      expect(level1ActCalls, 1);
      expect(find.byType(BottomSheet), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'C5: narrowing a covered desktop menu keeps the cover current and mirrors once uncovered',
    (t) async {
      final tracker = _RouteTracker();
      await _open(t, desktop: true, tracker: tracker);
      await t.tap(find.text('More'));
      await t.pumpAndSettle();
      expect(find.text('Child'), findsOneWidget);

      final nav = Navigator.of(
        t.element(find.text('More')),
        rootNavigator: true,
      );
      final cover = RawDialogRoute<void>(
        pageBuilder: (_, _, _) => const Dialog(child: Text('CoverDialog')),
      );
      nav.push(cover);
      await t.pumpAndSettle();
      expect(cover.isCurrent, isTrue);

      // Narrow below desktop while covered: cover must stay current, no child pushed above it.
      t.view.physicalSize = const Size(400, 800);
      await t.pumpAndSettle();
      expect(cover.isCurrent, isTrue);
      expect(find.text('CoverDialog').hitTestable(), findsOneWidget);
      expect(tracker.live.last, same(cover));

      // Once the cover pops, the mobile sub-sheet mirrors cleanly above the menu.
      nav.pop();
      await t.pumpAndSettle();
      expect(find.text('CoverDialog'), findsNothing);
      expect(find.text('Child'), findsOneWidget);
      expect(find.byType(BottomSheet), findsNWidgets(2));
    },
  );

  testWidgets(
    'C5: narrowing during external desktop menu dismissal pushes no orphan sub-sheet',
    (t) async {
      final tracker = _RouteTracker();
      await _open(t, desktop: true, tracker: tracker);
      final baseCount = tracker.live.length - 1;
      await t.tap(find.text('More'));
      await t.pumpAndSettle();
      expect(find.text('Child'), findsOneWidget);

      // External pop (does not set KModalCloseOnce.closing).
      final nav = Navigator.of(
        t.element(find.text('More')),
        rootNavigator: true,
      );
      nav.pop();
      await t.pump();
      await t.pump(const Duration(milliseconds: 20));

      // Narrow while root dialog is still mounted and reversing out.
      t.view.physicalSize = const Size(400, 800);
      await t.pump();
      await t.pump();
      expect(tracker.live.length, baseCount);
      await t.pumpAndSettle();

      expect(t.takeException(), isNull);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Child'), findsNothing);
      expect(tracker.live.length, baseCount);
    },
  );

  testWidgets(
    'C6: widening to desktop during mobile action exit does not reuse panel GlobalKeys',
    (t) async {
      final tracker = _RouteTracker();
      var calls = 0;
      await _open(
        t,
        tracker: tracker,
        page: KMenuPage(
          groups: [
            [
              KMenuRow(
                title: 'More',
                opens: KMenuPage(
                  title: 'Child',
                  groups: [
                    [KMenuRow(title: 'Do', onTap: () => calls++)],
                  ],
                ),
              ),
            ],
          ],
        ),
      );
      final baseCount = tracker.live.length - 1;
      await t.tap(find.text('More'));
      await t.pumpAndSettle();

      // Trigger action in mobile child: starts coordinated exit with nonzero reverse duration.
      await t.tap(find.text('Do'));
      await t.pump();

      // Widen to desktop on the next frame before reverse animations complete.
      t.view.physicalSize = const Size(1400, 900);
      for (var i = 0; i < 15; i++) {
        await t.pump(const Duration(milliseconds: 30));
        expect(t.takeException(), isNull);
        // Exiting child panel must not be reparented into the desktop dialog host.
        expect(
          find.descendant(of: find.byType(Flow), matching: find.text('Do')),
          findsNothing,
        );
      }
      await t.pumpAndSettle();

      expect(t.takeException(), isNull);
      expect(calls, 1);
      expect(tracker.live.length, baseCount);
    },
  );

  testWidgets(
    'C10: pointer-opened mobile sub-sheet handles first ArrowDown and ArrowLeft immediately',
    (t) async {
      await _open(t);
      // Open level 1 and level 2 via pointer.
      await t.tap(find.text('More'));
      await t.pumpAndSettle();
      expect(find.text('Child'), findsOneWidget);

      // First ArrowDown enters keyboard mode and focuses level 1's first row.
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pump();
      expect(FocusManager.instance.primaryFocus, isA<MenuRowFocusNode>());

      // Retreat via ArrowLeft back to root, then reopen by pointer to depth 2.
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await t.pumpAndSettle();
      expect(find.text('Child'), findsNothing);

      // Reopen via mouse pointer so keyboard mode resets to false.
      await t.tap(find.text('More'), kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      await t.tap(find.text('Next'), kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      expect(find.text('Last'), findsOneWidget);

      // First ArrowLeft at depth 2 must retreat directly to level 1.
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await t.pumpAndSettle();
      expect(find.text('Last'), findsNothing);
      expect(find.text('Child'), findsOneWidget);

      // Second ArrowLeft retreats to root.
      await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await t.pumpAndSettle();
      expect(find.text('Child'), findsNothing);
      expect(find.text('More').hitTestable(), findsOneWidget);
    },
  );

  testWidgets(
    'desktop shows a visible scrollbar when parent or submenu body scrolls',
    (t) async {
      final longSub = KMenuPage(
        title: 'Long',
        groups: [
          [for (var i = 0; i < 25; i++) KMenuRow(title: 'Sub $i')],
        ],
      );
      await _open(
        t,
        desktop: true,
        page: KMenuPage(
          groups: [
            [
              KMenuRow(title: 'More', opens: longSub),
              for (var i = 0; i < 20; i++) KMenuRow(title: 'Row $i'),
            ],
          ],
        ),
      );
      final panels = find.byType(KMenuPanel);
      final rootBar = find.descendant(
        of: panels.first,
        matching: find.byType(Scrollbar),
      );
      expect(rootBar, findsOneWidget);
      expect(t.widget<Scrollbar>(rootBar).thumbVisibility, isTrue);
      expect(rootBar, paints..rrect());

      await t.tap(find.text('More'));
      await t.pumpAndSettle();
      final subBar = find.descendant(
        of: panels.last,
        matching: find.byType(Scrollbar),
      );
      expect(subBar, findsOneWidget);
      expect(t.widget<Scrollbar>(subBar).thumbVisibility, isTrue);
      expect(subBar, paints..rrect());
    },
  );

  testWidgets(
    'desktop hides scrollbar thumb when body fits and mobile omits Scrollbar',
    (t) async {
      await _open(t, desktop: true);
      final bar = find.descendant(
        of: find.byType(KMenuPanel),
        matching: find.byType(Scrollbar),
      );
      expect(bar, findsOneWidget);
      expect(bar, isNot(paints..rrect()));

      t.view.physicalSize = const Size(400, 800);
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(KMenuPanel),
          matching: find.byType(Scrollbar),
        ),
        findsNothing,
      );
    },
  );
}
