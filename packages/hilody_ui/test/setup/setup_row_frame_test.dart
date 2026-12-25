import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/src/widgets/setup/setup_row_frame.dart';
import 'package:flutter/services.dart';
import 'package:hilody_ui/hilody_ui.dart' show KDependentRows, SetupCard;
import 'package:hilody_ui/src/widgets/k_focus_ring.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

void main() {
  testWidgets('a coming-soon frame shows its label and ignores taps', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    var taps = 0;
    await tester.pumpWidget(
      host(
        SetupRowFrame(
          title: const Text('Equalizer'),
          comingSoon: true,
          soonLabel: 'Sắp có',
          trailing: const Text('hidden'),
          onTap: () => taps++,
        ),
      ),
    );
    expect(find.text('Sắp có'), findsOneWidget);
    expect(find.text('hidden'), findsNothing);
    await tester.tap(find.text('Equalizer'), warnIfMissed: false);
    expect(taps, 0);
  });

  testWidgets('an enabled frame taps and is not dimmed', (tester) async {
    useWindow(tester, const Size(400, 800));
    var taps = 0;
    await tester.pumpWidget(
      host(SetupRowFrame(title: const Text('Row'), onTap: () => taps++)),
    );
    await tester.tap(find.text('Row'));
    expect(taps, 1);
    expect(
      find.ancestor(of: find.text('Row'), matching: find.byType(Opacity)),
      findsNothing,
    );
  });

  testWidgets('hover and press use the row strengths', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(const SetupRowFrame(title: Text('Row'), onTap: _noop)),
    );
    final ink = Theme.of(tester.element(find.text('Row')))
        .colorScheme
        .onSurface;
    final well = tester.widget<InkWell>(find.byType(InkWell));
    expect(well.hoverColor, ink.withValues(alpha: 0.08));
    expect(well.highlightColor, ink.withValues(alpha: 0.10));
    expect(well.focusColor, ink.withValues(alpha: 0.10));
  });

  testWidgets('a disabled frame is dimmed and reports disabled', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      host(
        SetupRowFrame(title: const Text('Row'), enabled: false, onTap: () {}),
      ),
    );
    expect(
      find.ancestor(of: find.text('Row'), matching: find.byType(Opacity)),
      findsNothing,
    );
    expect(
      tester.getSemantics(find.text('Row')),
      matchesSemantics(label: 'Row', hasEnabledState: true, isEnabled: false),
    );
    handle.dispose();
  });

  testWidgets('keyboard focus shows the ring on a tappable row', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(SetupRowFrame(title: const Text('Row'), onTap: () {})),
    );
    expect(tester.widget<KFocusRing>(find.byType(KFocusRing)).visible, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(tester.widget<KFocusRing>(find.byType(KFocusRing)).visible, isTrue);
  });

  group('long press and secondary tap', () {
    testWidgets('both run on the row; a trailing button keeps its own', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      var long = 0, secondary = 0, buttons = 0;
      await tester.pumpWidget(
        host(
          SetupRowFrame(
            title: const Text('Row'),
            onLongPress: () => long++,
            onSecondaryTap: () => secondary++,
            trailing: IconButton(
              onPressed: () => buttons++,
              icon: const Text('btn'),
            ),
          ),
        ),
      );
      await tester.longPress(find.text('Row'));
      expect(long, 1);
      await tester.tap(find.text('Row'), buttons: kSecondaryButton);
      expect(secondary, 1);
      await tester.longPress(find.text('btn'));
      expect(long, 1);
      await tester.tap(find.text('btn'), buttons: kSecondaryButton);
      expect(secondary, 1);
      await tester.tap(find.text('btn'));
      expect(buttons, 1);
    });

    testWidgets('the long-press label is a custom semantics action', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      final handle = tester.ensureSemantics();
      var long = 0;
      await tester.pumpWidget(
        host(
          SetupRowFrame(
            title: const Text('Row'),
            onLongPress: () => long++,
            longPressLabel: 'Copy',
          ),
        ),
      );
      final data = tester.getSemantics(find.text('Row')).getSemanticsData();
      expect(
        data.customSemanticsActionIds!.map(
          (id) => CustomSemanticsAction.getAction(id)!.label,
        ),
        contains('Copy'),
      );
      handle.dispose();
    });
  });

  testWidgets('in a card the ring of the top and bottom rows follows the '
      "card's rounded corners and sits inside the row", (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        SetupCard(
          children: [
            for (final t in ['top', 'middle', 'bottom'])
              SetupRowFrame(title: Text(t), onTap: () {}),
          ],
        ),
      ),
    );
    final rings = <String, KFocusRing>{};
    for (final t in ['top', 'middle', 'bottom']) {
      rings[t] = tester.widget<KFocusRing>(
        find.ancestor(of: find.text(t), matching: find.byType(KFocusRing)),
      );
    }
    expect(rings['top']!.radius.topLeft.x, greaterThan(0));
    expect(rings['top']!.radius.bottomLeft, Radius.zero);
    expect(rings['middle']!.radius, BorderRadius.zero);
    expect(rings['bottom']!.radius.bottomRight.x, greaterThan(0));
    expect(rings['bottom']!.radius.topLeft, Radius.zero);
    for (final r in rings.values) {
      expect(r.inset, lessThan(0), reason: 'drawn inside the card edge');
    }
  });

  testWidgets('a row outside a card keeps its square ring on the edge', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(SetupRowFrame(title: const Text('alone'), onTap: () {})),
    );
    final ring = tester.widget<KFocusRing>(
      find.ancestor(of: find.text('alone'), matching: find.byType(KFocusRing)),
    );
    expect(ring.radius, BorderRadius.zero);
    expect(ring.inset, 0);
  });

  Widget cardWithDependent({required bool on}) => host(
    SetupCard(
      children: [
        SetupRowFrame(title: const Text('parent'), onTap: () {}),
        KDependentRows(
          visible: on,
          child: Column(
            children: [
              SetupRowFrame(title: const Text('dep1'), onTap: () {}),
              SetupRowFrame(title: const Text('dep2'), onTap: () {}),
            ],
          ),
        ),
      ],
    ),
    reduceMotion: true,
  );

  KFocusRing ringOf(WidgetTester tester, String t) => tester.widget<KFocusRing>(
    find.ancestor(of: find.text(t), matching: find.byType(KFocusRing)),
  );

  testWidgets('dependent rows on: only the last of them closes the card', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(cardWithDependent(on: true));
    expect(ringOf(tester, 'parent').radius.bottomLeft, Radius.zero);
    expect(ringOf(tester, 'dep1').radius.bottomLeft, Radius.zero);
    expect(ringOf(tester, 'dep1').radius.topLeft, Radius.zero);
    expect(ringOf(tester, 'dep2').radius.bottomLeft.x, greaterThan(0));
  });

  testWidgets('dependent rows off: the parent row closes the card', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(cardWithDependent(on: false));
    expect(ringOf(tester, 'parent').radius.bottomLeft.x, greaterThan(0));
    expect(ringOf(tester, 'parent').radius.topLeft.x, greaterThan(0));
  });

  testWidgets('keyed rows keep their state when a sibling is removed', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    Widget card(List<String> ids) => host(
      SetupCard(
        children: [
          for (final id in ids) _Stateful(key: ValueKey(id), label: id),
        ],
      ),
    );
    await tester.pumpWidget(card(['a', 'b', 'c']));
    final before = tester.state<_StatefulState>(
      find.byKey(const ValueKey('c')),
    );
    await tester.pumpWidget(card(['a', 'c']));
    final after = tester.state<_StatefulState>(find.byKey(const ValueKey('c')));
    expect(identical(before, after), isTrue);
  });

  testWidgets('the same const row three times: only the ends are edges', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        const SetupCard(
          children: [
            SetupRowFrame(title: Text('x'), onTap: _noop),
            SetupRowFrame(title: Text('x'), onTap: _noop),
            SetupRowFrame(title: Text('x'), onTap: _noop),
          ],
        ),
      ),
    );
    KFocusRing ring(int i) => tester.widget<KFocusRing>(
      find
          .ancestor(of: find.text('x').at(i), matching: find.byType(KFocusRing))
          .first,
    );
    expect(ring(0).radius.bottomLeft, Radius.zero);
    expect(ring(1).radius, BorderRadius.zero);
    expect(ring(2).radius.topLeft, Radius.zero);
  });
}

void _noop() {}

class _Stateful extends StatefulWidget {
  const _Stateful({super.key, required this.label});
  final String label;
  @override
  State<_Stateful> createState() => _StatefulState();
}

class _StatefulState extends State<_Stateful> {
  @override
  Widget build(BuildContext context) => Text(widget.label);
}
