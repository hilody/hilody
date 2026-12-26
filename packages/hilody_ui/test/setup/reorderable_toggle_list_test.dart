import 'dart:ui' show PointerDeviceKind, SemanticsAction;

import 'package:flutter/rendering.dart' show RendererBinding;
import 'package:flutter/services.dart' show SystemMouseCursors;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/finders.dart';
import '../support/host.dart';

List<ReorderableToggleItem<String>> _items(Set<String> on) => [
  for (final n in ['songs', 'albums', 'artists'])
    ReorderableToggleItem(value: n, title: Text(n), enabled: on.contains(n)),
];

Widget _list(
  Set<String> on, {
  void Function(int, int)? onReorder,
  void Function(String, bool)? onToggle,
}) => SingleChildScrollView(
  child: ReorderableToggleList<String>(
    items: _items(on),
    dragLabel: 'Drag to reorder',
    lockedLabel: 'locked',
    onReorder: onReorder ?? (_, _) {},
    onToggle: onToggle ?? (_, _) {},
  ),
);

/// The visible hover tooltips of the handles (not in semantics: the handle's
/// own label is the spoken name).
final _dragTooltips = find.byWidgetPredicate(
  (w) => w is Tooltip && w.message == 'Drag to reorder',
);

void main() {
  for (final (name, brightness, scale) in hostVariants) {
    testWidgets('renders handles and switches ($name)', (tester) async {
      useWindow(tester, const Size(360, 800));
      await tester.pumpWidget(
        host(
          _list({'songs', 'albums'}),
          brightness: brightness,
          textScale: scale,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byIcon(KIcons.dragIndicator), findsNWidgets(3));
      expect(find.byType(KSwitch), findsNWidgets(3));
    });
  }

  testWidgets('each handle is one semantics node without a tap action', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(_list({'songs', 'albums'})));
    // Every node that names the handle, by label or tooltip.
    final named = find.semantics.byPredicate((node) {
      final data = node.getSemanticsData();
      return data.label == 'Drag to reorder' ||
          data.tooltip == 'Drag to reorder';
    });
    expect(named, findsNWidgets(3));
    for (final node in named.evaluate()) {
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
    }
    handle.dispose();
  });

  testWidgets('toggling a row reports its value', (tester) async {
    useWindow(tester, const Size(400, 800));
    final toggles = <(String, bool)>[];
    await tester.pumpWidget(
      host(
        _list({'songs', 'albums'}, onToggle: (v, on) => toggles.add((v, on))),
      ),
    );
    await tester.tap(find.byType(KSwitch).at(2));
    await tester.tap(find.byType(KSwitch).at(0));
    expect(toggles, [('artists', true), ('songs', false)]);
  });

  testWidgets('the last enabled row is locked', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_list({'albums'})));
    final switches = tester.widgetList<KSwitch>(find.byType(KSwitch)).toList();
    // songs is off and may be turned on; albums is the only one on: locked.
    expect(switches[0].onChanged, isNotNull);
    expect(switches[1].onChanged, isNull);
    expect(switches[1].value, isTrue);
    expect(switches[0].value, isFalse);
  });

  testWidgets('dragging a handle reports from and the index after removal', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final moves = <(int, int)>[];
    await tester.pumpWidget(
      host(
        _list({
          'songs',
          'albums',
          'artists',
        }, onReorder: (f, t) => moves.add((f, t))),
      ),
    );
    final handle = find.byIcon(KIcons.dragIndicator).first;
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.moveBy(const Offset(0, 130));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(moves, [(0, 1)]);
  });

  testWidgets('the handle has a hover tooltip', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_list({'songs'})));
    expect(_dragTooltips, findsNWidgets(3));
  });

  testWidgets('a tap on the handle does not toggle the row', (tester) async {
    useWindow(tester, const Size(400, 800));
    final toggles = <(String, bool)>[];
    await tester.pumpWidget(
      host(
        _list({'songs', 'albums'}, onToggle: (v, on) => toggles.add((v, on))),
      ),
    );
    await tester.tap(find.byIcon(KIcons.dragIndicator).first);
    await tester.pump();
    expect(toggles, isEmpty);
  });

  testWidgets('the handle shows a grab cursor', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_list({'songs'})));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(
      tester.getCenter(find.byIcon(KIcons.dragIndicator).first),
    );
    await tester.pump();
    expect(
      RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1),
      SystemMouseCursors.grab,
    );
  });

  testWidgets('reduced motion lifts at once', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(_list({'songs', 'albums'}), reduceMotion: true),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.byIcon(KIcons.dragIndicator).first),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump();
    expect(
      tester
          .widgetList<Material>(
            find.ancestor(
              of: find.text('songs'),
              matching: find.byType(Material),
            ),
          )
          .map((m) => m.elevation),
      contains(6),
    );
    await gesture.up();
    await tester.pumpAndSettle();
  });

  group('rich rows', () {
    Widget rich({
      required bool on,
      String? problem,
      VoidCallback? onProblemTap,
      void Function(String, bool)? onToggle,
      bool keepOneOn = false,
    }) => SingleChildScrollView(
      child: ReorderableToggleList<String>(
        items: [
          ReorderableToggleItem(
            value: 'zing',
            title: const Text('Zing'),
            enabled: on,
            switchLabel: 'Zing for auto search',
            leading: const SizedBox.square(key: Key('icon'), dimension: 24),
            subtitle: 'Plugin · v3',
            problem: problem,
            onProblemTap: onProblemTap,
          ),
        ],
        dragLabel: 'Drag to reorder',
        keepOneOn: keepOneOn,
        onReorder: (_, _) {},
        onToggle: onToggle ?? (_, _) {},
      ),
    );

    testWidgets('shows leading, subtitle and exposes toggle state', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(host(rich(on: true)));
      expect(find.byKey(const Key('icon')), findsOneWidget);
      expect(find.text('Plugin · v3'), findsOneWidget);
      expect(
        tester.getSemantics(find.byType(KSwitch)),
        isSemantics(hasToggledState: true, isToggled: true, hasTapAction: true),
      );
      expect(_dragTooltips, findsOneWidget);
    });

    testWidgets('keepOneOn false lets the only row go off', (tester) async {
      useWindow(tester, const Size(400, 800));
      final toggles = <(String, bool)>[];
      await tester.pumpWidget(
        host(rich(on: true, onToggle: (v, on) => toggles.add((v, on)))),
      );
      await tester.tap(find.byType(KSwitch));
      expect(toggles, [('zing', false)]);
    });

    testWidgets('the problem line is a button that does not toggle', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      var taps = 0;
      final toggles = <(String, bool)>[];
      await tester.pumpWidget(
        host(
          rich(
            on: true,
            problem: 'Needs setup',
            onProblemTap: () => taps++,
            onToggle: (v, on) => toggles.add((v, on)),
          ),
        ),
      );
      expect(
        tester.getSemantics(find.text('Needs setup')),
        isSemantics(label: 'Needs setup', isButton: true, hasTapAction: true),
      );
      await tester.tap(find.text('Needs setup'));
      expect(taps, 1);
      expect(toggles, isEmpty);
    });

    testWidgets('a problem without a tap is plain text', (tester) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(host(rich(on: true, problem: 'Paused')));
      expect(find.text('Paused'), findsOneWidget);
      expect(
        tester.getSemantics(find.text('Paused')),
        isNot(isSemantics(isButton: true)),
      );
    });

    testWidgets('a problem alone replaces the subtitle', (tester) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(
          SingleChildScrollView(
            child: ReorderableToggleList<String>(
              items: const [
                ReorderableToggleItem(
                  value: 'a',
                  title: Text('A'),
                  enabled: true,
                  problem: 'Broken variable',
                ),
                ReorderableToggleItem(
                  value: 'b',
                  title: Text('B'),
                  enabled: true,
                  subtitle: 'Plugin',
                  problem: 'Needs setup',
                ),
              ],
              dragLabel: 'Drag',
              keepOneOn: false,
              onReorder: (_, _) {},
              onToggle: (_, _) {},
            ),
          ),
        ),
      );
      expect(find.text('Broken variable'), findsOneWidget);
      expect(find.text('Plugin'), findsOneWidget);
      expect(find.text('Needs setup'), findsOneWidget);
      final context = tester.element(find.text('Broken variable'));
      expect(
        tester.widget<Text>(find.text('Broken variable')).style?.color,
        Theme.of(context).colorScheme.error,
      );
    });
  });

  group('row tap', () {
    Widget tappable({
      required VoidCallback onTap,
      required void Function(String, bool) onToggle,
    }) => SingleChildScrollView(
      child: ReorderableToggleList<String>(
        items: [
          ReorderableToggleItem(
            value: 'p',
            title: const Text('Prompt'),
            enabled: true,
            switchLabel: 'Turn on Prompt',
            tapLabel: 'Prompt, open to edit',
            onTap: onTap,
          ),
        ],
        dragLabel: 'Drag',
        keepOneOn: false,
        onReorder: (_, _) {},
        onToggle: onToggle,
      ),
    );

    testWidgets('row tap calls onTap and does not toggle', (tester) async {
      useWindow(tester, const Size(400, 800));
      var taps = 0;
      final toggles = <(String, bool)>[];
      await tester.pumpWidget(
        host(
          tappable(
            onTap: () => taps++,
            onToggle: (v, on) => toggles.add((v, on)),
          ),
        ),
      );
      await tester.tap(find.text('Prompt'));
      expect(taps, 1);
      expect(toggles, isEmpty);
    });

    testWidgets('switch tap toggles only', (tester) async {
      useWindow(tester, const Size(400, 800));
      var taps = 0;
      final toggles = <(String, bool)>[];
      await tester.pumpWidget(
        host(
          tappable(
            onTap: () => taps++,
            onToggle: (v, on) => toggles.add((v, on)),
          ),
        ),
      );
      await tester.tap(find.byType(KSwitch));
      expect(taps, 0);
      expect(toggles, [('p', false)]);
    });

    testWidgets('row, switch and handle are announced separately', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        host(tappable(onTap: () {}, onToggle: (_, _) {})),
      );
      expect(find.semantics.byLabel('Prompt, open to edit'), findsOneWidget);
      expect(byToggledState('Turn on Prompt'), findsOneWidget);
      expect(find.semantics.byLabel('Drag'), findsOneWidget);
      handle.dispose();
    });
  });

  group('row without onTap', () {
    Widget plain(void Function(String, bool) onToggle) => SingleChildScrollView(
      child: ReorderableToggleList<String>(
        items: const [
          ReorderableToggleItem(
            value: 'p',
            title: Text('Prompt'),
            enabled: true,
            switchLabel: 'Turn on Prompt',
          ),
        ],
        dragLabel: 'Drag',
        keepOneOn: false,
        onReorder: (_, _) {},
        onToggle: onToggle,
      ),
    );

    testWidgets('handle is its own node, switch is announced, tap toggles', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      final handle = tester.ensureSemantics();
      final toggles = <(String, bool)>[];
      await tester.pumpWidget(host(plain((v, on) => toggles.add((v, on)))));
      expect(find.semantics.byLabel('Drag'), findsOneWidget);
      expect(byToggledState('Turn on Prompt'), findsOneWidget);
      await tester.tap(find.text('Prompt'));
      expect(toggles, [('p', false)]);
      handle.dispose();
    });
  });
}
