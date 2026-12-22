import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';
import '../support/scaled_host.dart';

List<KSortCriterion<String>> _criteria([int n = 3, String? firstLabel]) => [
  for (var i = 0; i < n; i++)
    KSortCriterion(
      value: 'c$i',
      label: i == 0 && firstLabel != null ? firstLabel : 'Criterion $i',
      icon: KIcons.songs,
    ),
];

class _Opener extends StatelessWidget {
  const _Opener({
    required this.onResult,
    this.count = 3,
    this.firstLabel,
    this.advanced = 'Advanced',
    this.align = Alignment.topRight,
  });

  final void Function(Future<KSortPick<String>?>) onResult;
  final int count;
  final String? firstLabel;
  final String? advanced;
  final Alignment align;

  @override
  Widget build(BuildContext context) {
    final key = GlobalKey();
    return Align(
      alignment: align,
      child: TextButton(
        key: key,
        onPressed: () => onResult(
          showKSortPopover<String>(
            context,
            anchor: key,
            criteria: _criteria(count, firstLabel),
            selected: 'c0',
            advancedLabel: advanced,
          ),
        ),
        child: const Text('open'),
      ),
    );
  }
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// The popover's own panel: the nearest Material above its content.
Finder _panel() => find.ancestor(
  of: find.byType(IntrinsicWidth),
  matching: find.byType(Material),
);

void main() {
  for (final (name, brightness, scale) in hostVariants) {
    testWidgets('anchored popover on mobile too ($name)', (tester) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        scaledHost(
          _Opener(onResult: (_) {}),
          brightness: brightness,
          textScale: scale,
        ),
      );
      await _open(tester);
      expect(find.text('Advanced'), findsOneWidget);
      expect(find.text('Criterion 2'), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  Future<Rect> openAt(
    WidgetTester tester,
    Size window,
    Alignment align, {
    TextDirection? dir,
    int count = 3,
    String? firstLabel,
  }) async {
    useWindow(tester, window);
    Widget opener = _Opener(
      onResult: (_) {},
      align: align,
      count: count,
      firstLabel: firstLabel,
    );
    if (dir != null) opener = Directionality(textDirection: dir, child: opener);
    await tester.pumpWidget(scaledHost(opener));
    await _open(tester);
    return tester.getRect(_panel());
  }

  testWidgets('centred on the anchor when there is room', (tester) async {
    final panel = await openAt(
      tester,
      const Size(400, 800),
      const Alignment(0, -1),
    );
    final chip = tester.getCenter(find.text('open')).dx;
    expect(panel.center.dx, closeTo(chip, 1));
  });

  testWidgets('near the left edge it shifts inward, keeping the margin', (
    tester,
  ) async {
    final panel = await openAt(
      tester,
      const Size(400, 800),
      const Alignment(-1, -1),
    );
    expect(panel.left, closeTo(KSpace.x4, 0.01));
    expect(panel.width, greaterThanOrEqualTo(KLayout.dropdownMinWidth));
  });

  testWidgets('near the right edge it shifts inward, keeping the margin', (
    tester,
  ) async {
    final panel = await openAt(
      tester,
      const Size(400, 800),
      const Alignment(1, -1),
    );
    expect(panel.right, closeTo(400 - KSpace.x4, 0.01));
  });

  testWidgets('a wide popover on a 320 px screen stays inside the margins', (
    tester,
  ) async {
    final panel = await openAt(
      tester,
      const Size(320, 800),
      const Alignment(0.8, -1),
      count: 4,
      firstLabel: 'A very long criterion name that needs the full width',
    );
    expect(panel.left, greaterThanOrEqualTo(KSpace.x4 - 0.01));
    expect(panel.right, lessThanOrEqualTo(320 - KSpace.x4 + 0.01));
    expect(panel.width, greaterThanOrEqualTo(KLayout.dropdownMinWidth));
    expect(panel.width, lessThanOrEqualTo(KLayout.dropdownMaxWidth));
    // The chip is off-centre, so the panel is clamped, not centred.
    final chip = tester.getCenter(find.text('open')).dx;
    expect((panel.center.dx - chip).abs(), greaterThan(1));
    expect(
      (panel.left - KSpace.x4).abs() < 0.01 ||
          (panel.right - (320 - KSpace.x4)).abs() < 0.01,
      isTrue,
    );
  });

  testWidgets('opens under the anchor', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(scaledHost(_Opener(onResult: (_) {})));
    final anchorBottom = tester.getBottomLeft(find.text('open')).dy;
    await _open(tester);
    expect(
      tester.getTopLeft(find.text('Advanced')).dy,
      greaterThan(anchorBottom),
    );
  });

  testWidgets('no direction row; Advanced is the first item, no state text', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(scaledHost(_Opener(onResult: (_) {})));
    await _open(tester);
    expect(find.text('A to Z'), findsNothing);
    expect(find.text('Z to A'), findsNothing);
    final advancedTop = tester.getTopLeft(find.text('Advanced')).dy;
    for (var i = 0; i < 3; i++) {
      expect(
        tester.getTopLeft(find.text('Criterion $i')).dy,
        greaterThan(advancedTop),
      );
    }
    // The row says only its name: no count or state next to it.
    expect(
      find.descendant(
        of: find.ancestor(
          of: find.text('Advanced'),
          matching: find.byType(SelectionRow),
        ),
        matching: find.byType(Text),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a criterion resolves to picked and closes', (tester) async {
    useWindow(tester, const Size(400, 800));
    late Future<KSortPick<String>?> result;
    await tester.pumpWidget(scaledHost(_Opener(onResult: (f) => result = f)));
    await _open(tester);
    await tester.tap(find.text('Criterion 1'));
    await tester.pumpAndSettle();
    final pick = await result;
    expect(pick, isA<KSortPicked<String>>());
    expect((pick! as KSortPicked<String>).value, 'c1');
    expect(find.text('Criterion 1'), findsNothing);
  });

  testWidgets('Advanced resolves to advanced and closes', (tester) async {
    useWindow(tester, const Size(400, 800));
    late Future<KSortPick<String>?> result;
    await tester.pumpWidget(scaledHost(_Opener(onResult: (f) => result = f)));
    await _open(tester);
    await tester.tap(find.text('Advanced'));
    await tester.pumpAndSettle();
    expect(await result, isA<KSortAdvanced<String>>());
    expect(find.text('Advanced'), findsNothing);
  });

  testWidgets('the criterion in use is selected, the others are not', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(scaledHost(_Opener(onResult: (_) {})));
    await _open(tester);
    expect(
      tester.getSemantics(find.text('Criterion 0')),
      isSemantics(isSelected: true, hasSelectedState: true),
    );
    expect(
      tester.getSemantics(find.text('Criterion 1')),
      isSemantics(isSelected: false, hasSelectedState: true),
    );
    handle.dispose();
  });

  testWidgets('Esc and a tap outside dismiss it with null', (tester) async {
    useWindow(tester, const Size(400, 800));
    late Future<KSortPick<String>?> result;
    await tester.pumpWidget(scaledHost(_Opener(onResult: (f) => result = f)));
    await _open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(await result, isNull);
    expect(find.text('Advanced'), findsNothing);

    await _open(tester);
    await tester.tapAt(const Offset(20, 700));
    await tester.pumpAndSettle();
    expect(find.text('Advanced'), findsNothing);
  });

  testWidgets('Back dismisses it', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(scaledHost(_Opener(onResult: (_) {})));
    await _open(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Advanced'), findsNothing);
  });

  testWidgets('the chosen row has keyboard focus: Enter picks it', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    late Future<KSortPick<String>?> result;
    await tester.pumpWidget(scaledHost(_Opener(onResult: (f) => result = f)));
    await _open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect((await result)! as KSortPicked<String>, isA<KSortPicked<String>>());
  });

  testWidgets('12 criteria scroll, height <= 360, Advanced stays visible', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(scaledHost(_Opener(onResult: (_) {}, count: 12)));
    await _open(tester);
    final panel = tester.getRect(_panel().first);
    expect(panel.height, lessThanOrEqualTo(KLayout.dropdownMaxHeight));
    expect(panel.height, greaterThan(300), reason: 'full, not collapsed');
    // Rows past the panel are built but clipped away below it.
    expect(
      tester.getTopLeft(find.text('Criterion 11')).dy,
      greaterThan(panel.bottom),
    );
    final advancedTop = tester.getTopLeft(find.text('Advanced')).dy;
    await tester.drag(find.text('Criterion 2'), const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Criterion 11')).dy,
      lessThan(panel.bottom),
    );
    expect(tester.getTopLeft(find.text('Advanced')).dy, advancedTop);
    expect(tester.takeException(), isNull);
  });

  testWidgets('criteria hit areas touch (tints end up 4 dp apart)', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(scaledHost(_Opener(onResult: (_) {})));
    await _open(tester);
    Rect row(String t) => tester.getRect(
      find.ancestor(of: find.text(t), matching: find.byType(SelectionRow)),
    );
    expect(row('Criterion 1').top - row('Criterion 0').bottom, 0);
  });

  for (final (name, size) in [
    ('mobile', const Size(400, 800)),
    ('desktop', const Size(1300, 800)),
  ]) {
    testWidgets('rows are 40 tall on $name', (tester) async {
      useWindow(tester, size);
      await tester.pumpWidget(scaledHost(_Opener(onResult: (_) {})));
      await _open(tester);
      final r = tester.getRect(
        find.ancestor(
          of: find.text('Criterion 0'),
          matching: find.byType(SelectionRow),
        ),
      );
      expect(r.height, KLayout.dropdownRowHeight);
    });
  }

  testWidgets('200 % text: rows grow, no overflow', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      scaledHost(_Opener(onResult: (_) {}), textScale: 2),
    );
    await _open(tester);
    final r = tester.getRect(
      find.ancestor(
        of: find.text('Criterion 0'),
        matching: find.byType(SelectionRow),
      ),
    );
    expect(r.height, greaterThanOrEqualTo(KLayout.dropdownRowHeight));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a short screen caps the height at 70 %', (tester) async {
    useWindow(tester, const Size(400, 400));
    await tester.pumpWidget(scaledHost(_Opener(onResult: (_) {}, count: 12)));
    await _open(tester);
    expect(tester.getRect(_panel().first).height, lessThanOrEqualTo(280));
    expect(tester.takeException(), isNull);
  });

  testWidgets('width follows the content between 160 and 280', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      scaledHost(
        _Opener(
          onResult: (_) {},
          firstLabel:
              'A criterion name that is far too long for the dropdown to show',
        ),
      ),
    );
    await _open(tester);
    expect(
      tester.getRect(_panel().first).width,
      lessThanOrEqualTo(KLayout.dropdownMaxWidth),
    );
    expect(tester.takeException(), isNull);
    await tester.tapAt(const Offset(20, 700));
    await tester.pumpAndSettle();

    await tester.pumpWidget(
      scaledHost(_Opener(onResult: (_) {}, count: 1), textScale: 1.0),
    );
    await _open(tester);
    expect(
      tester.getRect(_panel().first).width,
      greaterThanOrEqualTo(KLayout.dropdownMinWidth),
    );
  });

  testWidgets('flips above the anchor near the bottom edge', (tester) async {
    useWindow(tester, const Size(400, 500));
    await tester.pumpWidget(
      scaledHost(_Opener(onResult: (_) {}, align: Alignment.bottomRight)),
    );
    final anchorTop = tester.getTopLeft(find.text('open')).dy;
    await _open(tester);
    expect(
      tester.getBottomLeft(find.text('Criterion 2')).dy,
      lessThan(anchorTop),
    );
  });

  testWidgets('without an Advanced label the row is left out', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      scaledHost(_Opener(onResult: (_) {}, advanced: null)),
    );
    await _open(tester);
    expect(find.text('Advanced'), findsNothing);
    expect(find.text('Criterion 0'), findsOneWidget);
  });

  // The navigator swallows a second touch; a callback already on its way
  // (a key, a screen reader) is not.
  testWidgets('a row run twice closes one route', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => Scaffold(body: _Opener(onResult: (_) {})),
              ),
            ),
            child: const Text('page'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('page'));
    await tester.pumpAndSettle();
    await _open(tester);
    final row = tester.widget<SelectionRow>(
      find.widgetWithText(SelectionRow, 'Criterion 1'),
    );
    row.onTap!();
    row.onTap!();
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('a choice outside the list focuses the first row', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) {
            final key = GlobalKey();
            return TextButton(
              key: key,
              onPressed: () => showKSortPopover<String>(
                context,
                anchor: key,
                criteria: _criteria(),
                selected: 'gone',
              ),
              child: const Text('open'),
            );
          },
        ),
      ),
    );
    await _open(tester);
    final focused = FocusManager.instance.primaryFocus!.context!;
    expect(
      focused.findAncestorWidgetOfExactType<SelectionRow>(),
      same(
        tester.widget<SelectionRow>(
          find.widgetWithText(SelectionRow, 'Criterion 0'),
        ),
      ),
    );
  });

  testWidgets('a window resized under 16 dp does not throw', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_Opener(onResult: (_) {}, advanced: null)));
    await _open(tester);
    tester.view.physicalSize = const Size(400, 14);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a very low window scrolls the whole panel, "Advanced" too', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    Future<KSortPick<String>?>? result;
    await tester.pumpWidget(
      host(_Opener(onResult: (r) => result = r, advanced: 'Nâng cao…')),
    );
    await _open(tester);
    tester.view.physicalSize = const Size(400, 80);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Criterion 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Criterion 2'));
    await tester.pumpAndSettle();
    expect((await result! as KSortPicked<String>).value, 'c2');
  });

  testWidgets('opened above the anchor, a shrunk window keeps it inside', (
    tester,
  ) async {
    useWindow(tester, const Size(900, 800));
    await tester.pumpWidget(
      host(_Opener(onResult: (_) {}, align: Alignment.bottomRight, count: 12)),
    );
    await _open(tester);
    tester.view.physicalSize = const Size(900, 200);
    await tester.pumpAndSettle();
    final panel = tester.getRect(_panel().first);
    expect(panel.top, greaterThanOrEqualTo(0));
    expect(panel.bottom, lessThanOrEqualTo(200));
  });

  testWidgets(
    'a low window that shrinks further keeps the focused row in view',
    (tester) async {
      useWindow(tester, const Size(900, 300));
      await tester.pumpWidget(host(_Opener(onResult: (_) {}, count: 12)));
      await _open(tester);
      for (var i = 0; i < 9; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      for (final height in [225.0, 100.0]) {
        tester.view.physicalSize = Size(900, height);
        await tester.pumpAndSettle();
        final panel = tester.getRect(_panel().first);
        final row = tester.getRect(find.text('Criterion 9'));
        expect(
          panel.top <= row.top && row.bottom <= panel.bottom,
          isTrue,
          reason: 'height $height: $row outside $panel',
        );
      }
    },
  );

  testWidgets('a window that turns very low keeps the focused row, in view', (
    tester,
  ) async {
    useWindow(tester, const Size(900, 300));
    await tester.pumpWidget(host(_Opener(onResult: (_) {}, count: 12)));
    await _open(tester);
    for (var i = 0; i < 9; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    bool focused() =>
        Focus.of(tester.element(find.text('Criterion 9'))).hasPrimaryFocus;
    expect(focused(), isTrue);
    for (final height in [200.0, 300.0]) {
      tester.view.physicalSize = Size(900, height);
      await tester.pumpAndSettle();
      expect(focused(), isTrue, reason: 'height $height');
      final panel = tester.getRect(_panel());
      final row = tester.getRect(find.text('Criterion 9'));
      expect(panel.top <= row.top && row.bottom <= panel.bottom, isTrue);
    }
  });

  testWidgets('a low screen: the panel keeps clear of the system bars', (
    tester,
  ) async {
    useWindow(tester, const Size(800, 390));
    tester.view.viewPadding = const FakeViewPadding(top: 30, bottom: 24);
    addTearDown(tester.view.resetViewPadding);
    await tester.pumpWidget(
      host(_Opener(onResult: (_) {}, count: 12, align: Alignment.centerRight)),
    );
    await _open(tester);
    final panel = tester.getRect(_panel());
    expect(panel.top, greaterThanOrEqualTo(30));
    expect(panel.bottom, lessThanOrEqualTo(390 - 24));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a cutout at the side: the panel keeps clear of it', (
    tester,
  ) async {
    useWindow(tester, const Size(800, 390));
    tester.view.viewPadding = const FakeViewPadding(left: 48);
    addTearDown(tester.view.resetViewPadding);
    await tester.pumpWidget(
      host(
        _Opener(
          onResult: (_) {},
          firstLabel: 'A rather long criterion name',
          align: Alignment.topLeft,
        ),
      ),
    );
    await _open(tester);
    expect(tester.getRect(_panel()).left, greaterThanOrEqualTo(48));
  });
}
