import 'dart:ui' show SemanticsAction;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

const _items = [
  KBottomBarItem(
    icon: Icons.home_outlined,
    selectedIcon: Icons.home,
    label: 'Home',
  ),
  KBottomBarItem(
    icon: Icons.album_outlined,
    selectedIcon: Icons.album,
    label: 'Albums',
  ),
  KBottomBarItem(
    icon: Icons.list_outlined,
    selectedIcon: Icons.list,
    label: 'Lists',
  ),
  KBottomBarItem(
    icon: Icons.person_outlined,
    selectedIcon: Icons.person,
    label: 'Artists',
  ),
];

void _ignore(int _) {}

Widget bar({
  int? selected = 0,
  ValueChanged<int>? onSelected,
  List<KBottomBarItem> items = _items,
  double width = 360,
}) => Align(
  alignment: Alignment.bottomCenter,
  child: SizedBox(
    width: width,
    child: KBottomBar(
      items: items,
      selectedIndex: selected,
      onSelected: onSelected ?? (_) {},
    ),
  ),
);

/// The button named [label] through semantics.
Finder button(String label) => find.bySemanticsLabel(label);

Finder get pills => find.descendant(
  of: find.byType(KBottomBar),
  matching: find.byWidgetPredicate(
    (w) =>
        w is AnimatedContainer &&
        w.constraints?.maxHeight == KLayout.bottomBarPillHeight,
  ),
);

Color? pillColor(WidgetTester tester, int index) {
  // The painted colour, mid-animation included (not the target).
  final box = tester.widget<DecoratedBox>(
    find
        .descendant(of: pills.at(index), matching: find.byType(DecoratedBox))
        .first,
  );
  return (box.decoration as BoxDecoration).color;
}

Color transparentPill(WidgetTester tester) =>
    scheme(tester).secondaryContainer.withValues(alpha: 0);

Color iconColor(WidgetTester tester, IconData icon) =>
    tester.widget<Icon>(find.byIcon(icon)).color!;

ColorScheme scheme(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(KBottomBar))).colorScheme;

void main() {
  tearDown(
    () => FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.automatic,
  );

  group('state', () {
    testWidgets('the selected button is a selected button node', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(host(bar(selected: 1)));
      expect(
        tester.getSemantics(button('Albums')),
        isSemantics(
          label: 'Albums',
          isButton: true,
          isEnabled: true,
          hasEnabledState: true,
          isSelected: true,
          hasSelectedState: true,
          hasTapAction: true,
          isFocusable: true,
          hasFocusAction: true,
        ),
      );
      expect(
        tester.getSemantics(button('Home')),
        isSemantics(
          label: 'Home',
          isButton: true,
          isEnabled: true,
          hasEnabledState: true,
          isSelected: false,
          hasSelectedState: true,
          hasTapAction: true,
          isFocusable: true,
          hasFocusAction: true,
        ),
      );
      handle.dispose();
    });

    testWidgets('selectedIndex null: none is selected', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(host(bar(selected: null)));
      for (final item in _items) {
        expect(
          tester.getSemantics(button(item.label)),
          isSemantics(
            label: item.label,
            isButton: true,
            isEnabled: true,
            hasEnabledState: true,
            isSelected: false,
            hasSelectedState: true,
            hasTapAction: true,
            isFocusable: true,
            hasFocusAction: true,
          ),
        );
      }
      handle.dispose();
    });

    testWidgets('the focus action moves keyboard focus to the button', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(host(bar()));
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        isNot('KBottomBarButton'),
      );
      tester.semantics.performAction(
        find.semantics.byLabel('Albums'),
        SemanticsAction.focus,
      );
      await tester.pump();
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'KBottomBarButton',
      );
      handle.dispose();
    });

    testWidgets('the label is announced once, not again by the tooltip', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(host(bar()));
      expect(button('Home'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('no items renders nothing', (tester) async {
      await tester.pumpWidget(
        host(
          const Align(
            alignment: Alignment.bottomCenter,
            child: KBottomBar(
              items: [],
              selectedIndex: null,
              onSelected: _ignore,
            ),
          ),
        ),
      );
      expect(tester.getSize(find.byType(KBottomBar)), Size.zero);
    });
  });

  group('input', () {
    testWidgets('a tap reports the index of the button', (tester) async {
      final taps = <int>[];
      await tester.pumpWidget(host(bar(onSelected: taps.add)));
      await tester.tap(find.byIcon(Icons.list_outlined));
      await tester.tap(find.byIcon(Icons.home));
      expect(taps, [2, 0]);
    });

    testWidgets('a tap gives the platform tap feedback', (tester) async {
      final sounds = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemSound.play') sounds.add(call.arguments);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.pumpWidget(host(bar()));
      await tester.tap(find.byIcon(Icons.list_outlined));
      expect(sounds, [SystemSoundType.click.toString()]);
    });

    testWidgets('a tap on the empty part of a button counts', (tester) async {
      final taps = <int>[];
      await tester.pumpWidget(host(bar(onSelected: taps.add)));
      final bottom = tester.getBottomLeft(find.byType(KBottomBar));
      await tester.tapAt(bottom + const Offset(20, -2));
      expect(taps, [0]);
    });

    testWidgets('Tab reaches a button, Enter and Space activate it', (
      tester,
    ) async {
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      final taps = <int>[];
      await tester.pumpWidget(host(bar(onSelected: taps.add)));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      expect(taps, [1, 1]);
    });

    testWidgets('keyboard focus draws a 2 dp primary ring, a pointer none', (
      tester,
    ) async {
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      await tester.pumpWidget(host(bar()));
      expect(_ring(), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(_ring(), findsOneWidget);
      final decoration =
          tester.widget<DecoratedBox>(_ring()).decoration as BoxDecoration;
      final border = decoration.border! as Border;
      expect(border.top.width, 2);
      expect(border.top.color, scheme(tester).primary);

      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTouch;
      await tester.pump();
      expect(_ring(), findsNothing);
    });
  });

  group('look', () {
    for (final (name, brightness, scale) in hostVariants) {
      testWidgets('selected pill and colours, $name', (tester) async {
        await tester.pumpWidget(
          host(bar(selected: 1), brightness: brightness, textScale: scale),
        );
        final s = scheme(tester);
        expect(pillColor(tester, 1), s.secondaryContainer);
        expect(pillColor(tester, 0), transparentPill(tester));
        expect(iconColor(tester, Icons.album), s.onSecondaryContainer);
        expect(iconColor(tester, Icons.home_outlined), s.onSurfaceVariant);
        expect(find.byIcon(Icons.album_outlined), findsNothing);
        expect(tester.getSize(pills.at(1)), const Size(64, 32));
        final material = tester.widget<Material>(
          find
              .descendant(
                of: find.byType(KBottomBar),
                matching: find.byType(Material),
              )
              .first,
        );
        expect(material.color, s.surfaceContainerHigh);
        expect(material.elevation, 3);
        expect(material.shadowColor, s.shadow);
        expect(
          material.shape,
          RoundedRectangleBorder(borderRadius: KRadius.floating),
        );
        expect(KRadius.floating, const BorderRadius.all(Radius.circular(14)));
      });
    }

    testWidgets('a tight 72 height is filled, the pill stays centred', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              width: 360,
              height: 72,
              child: KBottomBar(
                items: _items,
                selectedIndex: 0,
                onSelected: _ignore,
              ),
            ),
          ),
        ),
      );
      final bar = find.byType(KBottomBar);
      expect(tester.getSize(bar).height, 72);
      expect(tester.getSize(pills.first), const Size(64, 32));
      expect(tester.getCenter(pills.first).dy, tester.getCenter(bar).dy);
    });

    testWidgets('no item selected: no pill is filled', (tester) async {
      await tester.pumpWidget(host(bar(selected: null)));
      for (var i = 0; i < _items.length; i++) {
        expect(pillColor(tester, i), transparentPill(tester));
      }
    });

    testWidgets('hover and press draw a state layer on the pill', (
      tester,
    ) async {
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      await tester.pumpWidget(host(bar(selected: 0)));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.byIcon(Icons.album_outlined)));
      await tester.pumpAndSettle();
      final hovered = pillColor(tester, 1)!;
      expect(hovered.a, closeTo(0.08, 0.01));
      expect(
        hovered.toARGB32() & 0xFFFFFF,
        scheme(tester).onSurfaceVariant.toARGB32() & 0xFFFFFF,
      );
      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      expect(pillColor(tester, 1), transparentPill(tester));
    });

    testWidgets('200 % text leaves the bar and the buttons unchanged', (
      tester,
    ) async {
      await tester.pumpWidget(host(bar()));
      final barSize = tester.getSize(find.byType(KBottomBar));
      final pillSize = tester.getSize(pills.first);
      await tester.pumpWidget(host(bar(), textScale: 2));
      expect(tester.getSize(find.byType(KBottomBar)), barSize);
      expect(tester.getSize(pills.first), pillSize);
      expect(barSize.height, KLayout.bottomBar);
    });

    testWidgets('a 304 wide bar fits five buttons, all targets >= 48', (
      tester,
    ) async {
      useWindow(tester, const Size(320, 640));
      final five = [
        ..._items,
        const KBottomBarItem(
          icon: Icons.settings_outlined,
          selectedIcon: Icons.settings,
          label: 'Settings',
        ),
      ];
      await tester.pumpWidget(host(bar(items: five, width: 304)));
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(KBottomBar)).width, 304);
      // (304 - 8) / 5 = 59.2 per button, pill 55.2: the 2 dp focus ring still
      // ends inside its own button.
      expect(tester.getSize(pills.first).width, closeTo(55.2, 0.01));
      final gap =
          tester.getTopLeft(pills.at(1)).dx -
          tester.getTopRight(pills.first).dx;
      expect(gap, closeTo(4, 0.01));
      for (final item in five) {
        final size = tester.getSize(
          find
              .ancestor(
                of: find.byIcon(
                  item.icon == _items[0].icon ? item.selectedIcon : item.icon,
                ),
                matching: find.byType(GestureDetector),
              )
              .first,
        );
        expect(
          size.width,
          greaterThanOrEqualTo(KLayout.minTarget),
          reason: item.label,
        );
        expect(
          size.height,
          greaterThanOrEqualTo(KLayout.minTarget),
          reason: item.label,
        );
      }
    });

    testWidgets(
      'a pill keeps 4 dp from its button edges when narrower than 64',
      (tester) async {
        await tester.pumpWidget(host(bar(width: 4 * 50 + 8)));
        expect(tester.getSize(pills.first).width, 46);
        await tester.pumpWidget(host(bar(width: 4 * 80 + 8)));
        await tester.pumpAndSettle();
        expect(tester.getSize(pills.first).width, 64);
      },
    );
  });

  group('motion', () {
    testWidgets('the pill animates with motion on', (tester) async {
      await tester.pumpWidget(host(bar(selected: 0)));
      await tester.pumpWidget(host(bar(selected: 1)));
      await tester.pump(KMotion.fast ~/ 2);
      final mid = pillColor(tester, 1)!;
      expect(mid, isNot(scheme(tester).secondaryContainer));
      await tester.pumpAndSettle();
      expect(pillColor(tester, 1), scheme(tester).secondaryContainer);
    });

    testWidgets('reduced motion: the pill changes at once', (tester) async {
      await tester.pumpWidget(host(bar(selected: 0), reduceMotion: true));
      await tester.pumpWidget(host(bar(selected: 1), reduceMotion: true));
      await tester.pump();
      expect(pillColor(tester, 1), scheme(tester).secondaryContainer);
      expect(pillColor(tester, 0), transparentPill(tester));
    });
  });
}

Finder _ring() => find.byWidgetPredicate(
  (w) =>
      w is DecoratedBox &&
      w.decoration is BoxDecoration &&
      (w.decoration as BoxDecoration).border != null,
);
