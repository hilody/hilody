import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/finders.dart';
import 'support/host.dart';

const _desktop = Size(1300, 800);
const _mobile = Size(400, 800);

/// True while the action [tooltip] is hidden: out of sight and out of the Tab
/// order, its slot kept.
bool _hidden(WidgetTester tester, String tooltip) {
  return tester
      .widgetList<ExcludeFocus>(
        find.ancestor(
          of: byIconButton(tooltip),
          matching: find.byType(ExcludeFocus),
        ),
      )
      .any((exclude) => exclude.excluding);
}

Future<TestGesture> _mouse(WidgetTester tester) async {
  final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await gesture.addPointer(location: const Offset(1000, 700));
  addTearDown(gesture.removePointer);
  return gesture;
}

SelectionRow _quietRow({bool selected = false, VoidCallback? onTap}) =>
    SelectionRow(
      title: const Text('Row'),
      selected: selected,
      onTap: onTap,
      actions: [
        SelectionRowAction(
          icon: Icons.settings,
          tooltip: 'settings',
          quiet: true,
          onPressed: () {},
        ),
      ],
    );

void main() {
  testWidgets(
    'two actions render and fire; tapping one never selects the row',
    (tester) async {
      useWindow(tester, _desktop);
      var taps = 0;
      final fired = <String>[];
      await tester.pumpWidget(
        host(
          SelectionRow(
            title: const Text('Row'),
            selected: false,
            onTap: () => taps++,
            actions: [
              SelectionRowAction(
                icon: Icons.settings,
                tooltip: 'one',
                onPressed: () => fired.add('one'),
              ),
              SelectionRowAction(
                icon: Icons.close,
                tooltip: 'two',
                onPressed: () => fired.add('two'),
              ),
            ],
          ),
        ),
      );
      await tester.tap(byIconButton('one'));
      await tester.tap(byIconButton('two'));
      expect(fired, ['one', 'two']);
      expect(taps, 0);
    },
  );

  testWidgets('trailingAction and actions both render', (tester) async {
    await tester.pumpWidget(
      host(
        SelectionRow(
          title: const Text('Row'),
          selected: false,
          trailingAction: SelectionRowAction(
            icon: Icons.close,
            tooltip: 'first',
            onPressed: () {},
          ),
          actions: [
            SelectionRowAction(
              icon: Icons.settings,
              tooltip: 'second',
              onPressed: () {},
            ),
          ],
        ),
      ),
    );
    expect(byIconButton('first'), findsOneWidget);
    expect(byIconButton('second'), findsOneWidget);
  });

  group('quiet action', () {
    testWidgets('desktop: hidden, then shown by hover', (tester) async {
      useWindow(tester, _desktop);
      await tester.pumpWidget(host(_quietRow()));
      expect(_hidden(tester, 'settings'), isTrue);
      final mouse = await _mouse(tester);
      await mouse.moveTo(tester.getCenter(find.text('Row')));
      await tester.pump();
      expect(_hidden(tester, 'settings'), isFalse);
      await mouse.moveTo(const Offset(1000, 700));
      await tester.pump();
      expect(_hidden(tester, 'settings'), isTrue);
    });

    testWidgets('desktop: shown by focus, and reachable with Tab next', (
      tester,
    ) async {
      useWindow(tester, _desktop);
      await tester.pumpWidget(host(_quietRow(onTap: () {})));
      expect(_hidden(tester, 'settings'), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(_hidden(tester, 'settings'), isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final focus = FocusManager.instance.primaryFocus?.context;
      expect(
        focus?.findAncestorWidgetOfExactType<KIconButton>()?.tooltip,
        'settings',
      );
    });

    testWidgets('desktop: shown while selected', (tester) async {
      useWindow(tester, _desktop);
      await tester.pumpWidget(host(_quietRow(selected: true)));
      expect(_hidden(tester, 'settings'), isFalse);
    });

    testWidgets('mobile: always shown', (tester) async {
      useWindow(tester, _mobile);
      await tester.pumpWidget(host(_quietRow()));
      expect(byIconButton('settings'), findsOneWidget);
      expect(_hidden(tester, 'settings'), isFalse);
    });

    testWidgets('a hidden action keeps its slot', (tester) async {
      useWindow(tester, _desktop);
      await tester.pumpWidget(host(_quietRow()));
      final hiddenWidth = tester.getSize(find.text('Row')).width;
      await tester.pumpWidget(host(_quietRow(selected: true)));
      expect(tester.getSize(find.text('Row')).width, hiddenWidth);
    });
  });

  testWidgets('toggled action reports its state through semantics', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    Widget row(bool on) => host(
      SelectionRow(
        title: const Text('Row'),
        selected: false,
        actions: [
          SelectionRowAction(
            icon: KIcons.pin,
            selectedIcon: KIcons.pinFilled,
            tooltip: 'pin',
            toggled: on,
            onPressed: () {},
          ),
        ],
      ),
    );
    await tester.pumpWidget(row(false));
    expect(byToggledState('pin', on: false), findsOneWidget);
    await tester.pumpWidget(row(true));
    expect(byToggledState('pin'), findsOneWidget);
    handle.dispose();
  });

  group('proLabel', () {
    Widget lockedRow({
      required VoidCallback onTap,
      required VoidCallback onAction,
      bool enabled = true,
    }) => host(
      SelectionRow(
        title: const Text('Cloud'),
        selected: false,
        enabled: enabled,
        proLabel: 'Pro',
        onTap: onTap,
        actions: [
          SelectionRowAction(
            icon: Icons.settings,
            tooltip: 'settings',
            onPressed: onAction,
          ),
        ],
      ),
    );

    testWidgets('still taps, shows the badge, actions work', (tester) async {
      var taps = 0;
      var acted = 0;
      await tester.pumpWidget(
        lockedRow(onTap: () => taps++, onAction: () => acted++),
      );
      expect(find.byType(ProBadge), findsOneWidget);
      expect(find.text('Pro'), findsOneWidget);
      await tester.tap(find.text('Cloud'));
      expect(taps, 1);
      await tester.tap(byIconButton('settings'));
      expect(acted, 1);
      expect(taps, 1);
    });

    testWidgets('badge and actions stay at full strength, text at half', (
      tester,
    ) async {
      await tester.pumpWidget(lockedRow(onTap: () {}, onAction: () {}));
      double opacityAbove(Finder f) => tester
          .widgetList<Opacity>(
            find.ancestor(of: f, matching: find.byType(Opacity)),
          )
          .fold(1.0, (a, o) => a * o.opacity);
      expect(opacityAbove(find.text('Cloud')), 0.5);
      expect(opacityAbove(find.text('Pro')), 1.0);
      expect(opacityAbove(byIconButton('settings')), 1.0);
    });

    testWidgets('enabled: false dims the whole row, badge and actions too', (
      tester,
    ) async {
      await tester.pumpWidget(
        lockedRow(onTap: () {}, onAction: () {}, enabled: false),
      );
      double opacityAbove(Finder f) => tester
          .widgetList<Opacity>(
            find.ancestor(of: f, matching: find.byType(Opacity)),
          )
          .fold(1.0, (a, o) => a * o.opacity);
      expect(opacityAbove(find.text('Pro')), 0.5);
      expect(opacityAbove(byIconButton('settings')), 0.5);
    });

    testWidgets('enabled: false is inert but keeps the badge', (tester) async {
      var taps = 0;
      var acted = 0;
      await tester.pumpWidget(
        lockedRow(onTap: () => taps++, onAction: () => acted++, enabled: false),
      );
      await tester.tap(find.text('Cloud'), warnIfMissed: false);
      await tester.tap(byIconButton('settings'), warnIfMissed: false);
      expect(taps, 0);
      expect(acted, 0);
      expect(find.text('Pro'), findsOneWidget);
    });
  });

  testWidgets('problem subtitle uses the error colour', (tester) async {
    await tester.pumpWidget(
      host(
        const Column(
          children: [
            SelectionRow(
              title: Text('A'),
              subtitle: Text('broken'),
              selected: false,
              problem: true,
            ),
            SelectionRow(
              title: Text('B'),
              subtitle: Text('fine'),
              selected: false,
            ),
          ],
        ),
      ),
    );
    final scheme = Theme.of(tester.element(find.text('A'))).colorScheme;
    Color? colorOf(String text) =>
        DefaultTextStyle.of(tester.element(find.text(text))).style.color;
    expect(colorOf('broken'), scheme.error);
    expect(colorOf('fine'), scheme.onSurfaceVariant);
  });
}
