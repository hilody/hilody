import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

/// The ring is the only bordered [DecoratedBox] under a [KFocusRing].
Finder _ring() => find.descendant(
  of: find.byType(KFocusRing),
  matching: find.byWidgetPredicate(
    (w) =>
        w is DecoratedBox &&
        w.decoration is BoxDecoration &&
        (w.decoration as BoxDecoration).border != null,
  ),
);

Widget _navRows() => host(
  Center(
    child: SizedBox(
      width: 216,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final label in const ['One', 'Two'])
            KNavRow(
              icon: Icons.home_outlined,
              selectedIcon: Icons.home,
              label: label,
              selected: false,
              onTap: () {},
            ),
        ],
      ),
    ),
  ),
);

/// True when the focused node lives inside the [index]-th [KNavRow].
bool _focusInRow(WidgetTester t, int index) {
  final ctx = FocusManager.instance.primaryFocus?.context;
  if (ctx == null) return false;
  final row = find.byType(KNavRow).at(index).evaluate().single;
  var inside = false;
  ctx.visitAncestorElements((e) {
    if (e == row) inside = true;
    return !inside;
  });
  return inside;
}

class _Probe extends StatefulWidget {
  const _Probe();
  static int created = 0;
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    _Probe.created++;
  }

  @override
  Widget build(BuildContext context) => const SizedBox(width: 40, height: 20);
}

Widget _ring_(Widget child, {required bool focused}) => host(
  Center(
    child: KFocusRing(
      focused: focused,
      radius: BorderRadius.circular(4),
      child: child,
    ),
  ),
);

void main() {
  tearDown(
    () => FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.automatic,
  );

  testWidgets('Tab through two nav rows keeps focus and draws one ring', (
    t,
  ) async {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    await t.pumpWidget(_navRows());
    expect(_ring(), findsNothing);

    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
    await t.pump();
    expect(_focusInRow(t, 0), isTrue, reason: 'first row keeps focus');
    expect(_ring(), findsOneWidget);

    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
    await t.pump();
    expect(_focusInRow(t, 1), isTrue, reason: 'Tab moves to second row');
    expect(_ring(), findsOneWidget);
  });

  testWidgets('no ring in touch highlight mode', (t) async {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTouch;
    await t.pumpWidget(_navRows());
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
    expect(_focusInRow(t, 0), isTrue);
    expect(_ring(), findsNothing);
  });

  testWidgets('child state survives the ring toggling', (t) async {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    _Probe.created = 0;
    await t.pumpWidget(_ring_(const _Probe(), focused: false));
    final before = t.state(find.byType(_Probe));
    await t.pumpWidget(_ring_(const _Probe(), focused: true));
    expect(_ring(), findsOneWidget);
    expect(t.state(find.byType(_Probe)), same(before));
    await t.pumpWidget(_ring_(const _Probe(), focused: false));
    expect(_ring(), findsNothing);
    expect(t.state(find.byType(_Probe)), same(before));
    expect(_Probe.created, 1);
  });

  testWidgets('KFocusInkWell tells the caller when focus moves', (t) async {
    final seen = <bool>[];
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await t.pumpWidget(
      host(
        Column(
          children: [
            KFocusInkWell(
              borderRadius: BorderRadius.zero,
              onTap: () {},
              onFocusChange: seen.add,
              child: const Text('a'),
            ),
            TextButton(
              focusNode: focus,
              onPressed: () {},
              child: const Text('b'),
            ),
          ],
        ),
      ),
    );
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
    focus.requestFocus();
    await t.pump();
    expect(seen, [true, false]);
  });

  group('child size is the same with and without the ring', () {
    Future<Size> sizeOf(
      WidgetTester t,
      Widget Function(Widget ring) wrap, {
      required bool focused,
    }) async {
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      await t.pumpWidget(
        host(
          wrap(
            KFocusRing(
              focused: focused,
              radius: BorderRadius.circular(4),
              child: const SizedBox(width: 40, height: 20),
            ),
          ),
        ),
      );
      return t.getSize(find.byType(SizedBox).last);
    }

    final cases = <String, Widget Function(Widget)>{
      'tight': (r) => Center(child: SizedBox(width: 100, height: 60, child: r)),
      'loose': (r) => Align(alignment: Alignment.topLeft, child: r),
      'unbounded row': (r) => Row(children: [r]),
      'unbounded column': (r) => Column(children: [r]),
    };
    for (final e in cases.entries) {
      testWidgets(e.key, (t) async {
        final off = await sizeOf(t, e.value, focused: false);
        final on = await sizeOf(t, e.value, focused: true);
        expect(on, off);
      });
    }

    testWidgets('tight constraints: ring stays as large as the box', (t) async {
      await sizeOf(t, cases['tight']!, focused: true);
      expect(t.getSize(find.byType(KFocusRing)), const Size(100, 60));
    });
  });
}
