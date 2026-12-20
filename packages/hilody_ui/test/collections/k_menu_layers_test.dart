import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/collections/k_menu_panel.dart';
import 'package:hilody_ui/src/widgets/collections/k_menu_row.dart';
import 'package:hilody_ui/src/widgets/k_sheet_grip.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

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
}) async {
  useWindow(t, Size(desktop ? 1300 : 400, 800));
  await t.pumpWidget(
    MaterialApp(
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
    await _open(t, desktop: true);
    await _key(t, LogicalKeyboardKey.enter);
    await _key(t, LogicalKeyboardKey.enter);
    final panels = find.byType(KMenuPanel);
    t.view.physicalSize = const Size(800, 800);
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    expect(
      t.getRect(panels.last).bottomRight,
      t.getRect(panels.first).bottomRight,
    );
    expect(t.getSize(find.widgetWithText(InkWell, 'Last')).height, 48);
    expect(find.text('Leaf').hitTestable(), findsOneWidget);
    t.view.physicalSize = const Size(1400, 800);
    await t.pumpAndSettle();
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
    'sheet keeps the taller parent, blocks it, and retreats one level',
    (t) async {
      await _open(t);
      final sheet = find.byType(BottomSheet);
      final before = t.getRect(sheet);
      final parentFocus = Focus.of(t.element(find.text('More')));
      final point = t.getCenter(find.text('More'));
      await t.tapAt(point);
      await t.pump();
      expect(parentFocus.canRequestFocus, isFalse);
      final start = t.getTopLeft(find.text('Child')).dy;
      await t.pumpAndSettle();
      expect(t.getTopLeft(find.text('Child')).dy, lessThan(start));
      expect(t.getRect(sheet), before);
      expect(find.text('More'), findsOneWidget);
      expect(find.text('More').hitTestable(), findsNothing);
      expect(
        find.semantics.byPredicate(
          (node) => node.getSemanticsData().label == 'More',
        ),
        findsNothing,
      );
      final scheme = Theme.of(t.element(sheet)).colorScheme;
      expect(
        find.descendant(
          of: sheet,
          matching: find.byWidgetPredicate(
            (w) =>
                w is ColoredBox &&
                w.color == scheme.scrim.withValues(alpha: .32),
          ),
        ),
        findsOneWidget,
      );
      await t.tap(find.text('Next'));
      await t.pumpAndSettle();
      expect(t.getRect(sheet), before);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Last'), findsNothing);
      expect(find.text('Next').hitTestable(), findsOneWidget);
      await t.tapAt(point);
      await t.pumpAndSettle();
      expect(find.text('Child'), findsNothing);
      expect(find.text('More').hitTestable(), findsOneWidget);
      expect(parentFocus.canRequestFocus, isTrue);
    },
  );

  testWidgets(
    'a taller child grows the sheet immediately with reduced motion',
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
      final sheet = find.byType(BottomSheet);
      final height = t.getSize(sheet).height;
      await t.tap(find.text('Small'));
      await t.pump();
      expect(t.getSize(sheet).height, greaterThan(height));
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
    'mobile scrim covers the grip and bottom while the child sits flush at sheet bottom',
    (t) async {
      t.view.viewPadding = const FakeViewPadding(bottom: 32);
      addTearDown(t.view.resetViewPadding);
      await _open(t);
      await t.tap(find.text('More'));
      await t.pumpAndSettle();

      final sheet = find.byType(BottomSheet);
      final sheetRect = t.getRect(sheet);
      final gripRect = t.getRect(find.byType(KSheetGrip));
      final scheme = Theme.of(t.element(sheet)).colorScheme;
      final scrim = find.descendant(
        of: sheet,
        matching: find.byWidgetPredicate(
          (w) =>
              w is ColoredBox &&
              w.color == scheme.scrim.withValues(alpha: KModalScrim.light),
        ),
      );
      expect(scrim, findsOneWidget);
      final scrimRect = t.getRect(scrim);
      expect(scrimRect, sheetRect);
      expect(scrimRect.top, lessThanOrEqualTo(gripRect.top));
      expect(scrimRect.bottom, greaterThanOrEqualTo(gripRect.bottom));
      expect(t.widget<BottomSheet>(sheet).clipBehavior, Clip.antiAlias);

      final childPanel = find.byType(KMenuPanel).last;
      final childSurface = find
          .ancestor(
            of: childPanel,
            matching: find.byWidgetPredicate(
              (w) => w is Material && w.shape == KModal.sheetShape,
            ),
          )
          .first;
      expect(t.getRect(childSurface).bottom, sheetRect.bottom);
      expect(t.getRect(childPanel).bottom, sheetRect.bottom - 32 - KSpace.x6);
    },
  );

  testWidgets(
    'mobile scrim appears immediately over the grip with reduced motion',
    (t) async {
      await _open(t, reduce: true);
      await t.tap(find.text('More'));
      await t.pump();

      final sheet = find.byType(BottomSheet);
      final scheme = Theme.of(t.element(sheet)).colorScheme;
      final scrim = find.descendant(
        of: sheet,
        matching: find.byWidgetPredicate(
          (w) =>
              w is ColoredBox &&
              w.color == scheme.scrim.withValues(alpha: KModalScrim.light),
        ),
      );
      expect(scrim, findsOneWidget);
      expect(t.getRect(scrim), t.getRect(sheet));
    },
  );

  testWidgets(
    'dragging the dimmed grip down closes the whole menu while a child is open',
    (t) async {
      await _open(t);
      await t.tap(find.text('More'));
      await t.pumpAndSettle();
      expect(find.text('Child'), findsOneWidget);

      final gripCenter = t.getCenter(find.byType(KSheetGrip));
      // Tapping the grip itself does not trigger the dimmed-parent back zone.
      await t.tapAt(gripCenter);
      await t.pumpAndSettle();
      expect(find.text('Child'), findsOneWidget);

      await t.flingFrom(gripCenter, const Offset(0, 300), 1000);
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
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
