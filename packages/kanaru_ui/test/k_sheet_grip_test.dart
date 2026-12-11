import 'dart:ui' show SemanticsAction;

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:kanaru_ui/src/widgets/k_sheet_grip.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

Widget _opener({
  KSheetDialog dialog = KSheetDialog.standard,
  bool draggable = true,
  bool fixedHeight = false,
  bool expand = false,
}) => Builder(
  builder: (context) => TextButton(
    onPressed: () => showKSheet<void>(
      context,
      dialog: dialog,
      draggable: draggable,
      fixedHeight: fixedHeight,
      builder: (_) => ColoredBox(
        key: const Key('body'),
        color: const Color(0x00000000),
        child: expand
            ? const SizedBox.expand()
            : const SizedBox(height: 100, width: double.infinity),
      ),
    ),
    child: const Text('open'),
  ),
);

Future<void> _open(WidgetTester tester, Widget opener) async {
  useWindow(tester, const Size(400, 800));
  await tester.pumpWidget(host(opener));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  for (final dialog in KSheetDialog.values) {
    group('grip ($dialog)', () {
      testWidgets('pill sits 14 dp under the sheet top, content under band', (
        tester,
      ) async {
        await _open(tester, _opener(dialog: dialog));
        final sheetTop = tester.getTopLeft(find.byType(BottomSheet)).dy;
        final pill = find.descendant(
          of: find.byType(KSheetGrip),
          matching: find.byType(DecoratedBox),
        );
        expect(tester.getSize(pill), const Size(32, 4));
        expect(tester.getTopLeft(pill).dy - sheetTop, 14);
        expect(
          tester.getTopLeft(find.byKey(const Key('body'))).dy - sheetTop,
          KSheetGrip.height,
        );
        final color =
            (tester.widget<DecoratedBox>(pill).decoration as BoxDecoration)
                .color;
        final outline = Theme.of(tester.element(pill)).colorScheme.outline;
        expect(color, outline.withValues(alpha: 0.6));
      });

      testWidgets('semantics tap on the grip closes the sheet', (tester) async {
        final handle = tester.ensureSemantics();
        await _open(tester, _opener(dialog: dialog));
        final label = _dismissLabel(tester);
        final node = tester.getSemantics(find.byType(KSheetGrip));
        expect(node.label, label);
        expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
        tester.semantics.tap(
          find.semantics.byPredicate((n) => n.id == node.id),
        );
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsNothing);
        handle.dispose();
      });

      testWidgets('not draggable: the grip exposes no dismiss node', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await _open(tester, _opener(dialog: dialog));
        final label = _dismissLabel(tester);
        final withGrip = find.semantics.byLabel(label).evaluate().length;
        await tester.tap(find.byType(ModalBarrier).last, warnIfMissed: false);
        await tester.pumpAndSettle();
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(withGrip, greaterThan(0));
        // Reopen without drag: one node fewer (the grip's), barrier stays.
        await tester.pumpWidget(
          host(_opener(dialog: dialog, draggable: false)),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(
          find.semantics.byLabel(label).evaluate().length,
          lessThan(withGrip),
        );
        handle.dispose();
      });

      testWidgets('dragging down from the content still dismisses', (
        tester,
      ) async {
        await _open(tester, _opener(dialog: dialog));
        await tester.fling(
          find.byKey(const Key('body')),
          const Offset(0, 500),
          2000,
        );
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsNothing);
      });

      testWidgets('fixed height: content fills the room under the grip', (
        tester,
      ) async {
        await _open(
          tester,
          _opener(
            dialog: dialog,
            fixedHeight: true,
            expand: dialog == KSheetDialog.standard,
          ),
        );
        expect(tester.takeException(), isNull);
        final sheet = tester.getRect(find.byType(BottomSheet));
        final pill = tester.getRect(
          find.descendant(
            of: find.byType(KSheetGrip),
            matching: find.byType(DecoratedBox),
          ),
        );
        expect(pill.top - sheet.top, 14);
        // The room under the grip: the body (standard) or the scroll view
        // that holds it (modal, content scrolls).
        final room = tester.getRect(
          dialog == KSheetDialog.modal
              ? find.byType(SingleChildScrollView)
              : find.byKey(const Key('body')),
        );
        expect(room.top - sheet.top, KSheetGrip.height);
        // gap under the content is KSpace.x2 (standard) / x6 (modal).
        final gap = dialog == KSheetDialog.modal ? KSpace.x6 : KSpace.x2;
        expect(room.bottom, sheet.bottom - gap);
      });

      testWidgets('keyboard up, long list: grip stays, content scrolls', (
        tester,
      ) async {
        useWindow(tester, const Size(400, 800));
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpWidget(
          host(
            Builder(
              builder: (context) => TextButton(
                onPressed: () => showKSheet<void>(
                  context,
                  dialog: dialog,
                  fixedHeight: true,
                  builder: (_) => SizedBox(
                    height: 3000,
                    child: ListView.builder(
                      itemCount: 100,
                      itemBuilder: (_, i) =>
                          SizedBox(height: 48, child: Text('row $i')),
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        final sheet = tester.getRect(find.byType(BottomSheet));
        expect(sheet.top, greaterThanOrEqualTo(0));
        expect(
          tester.getRect(find.text('row 0')).bottom,
          lessThanOrEqualTo(800 - 300),
        );
        final gripTop = tester.getTopLeft(find.byType(KSheetGrip)).dy;
        await tester.drag(find.text('row 1'), const Offset(0, -200));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.getTopLeft(find.byType(KSheetGrip)).dy, gripTop);
        expect(find.byType(BottomSheet), findsOneWidget);
      });
    });
  }

  testWidgets('dark theme: pill is the dark outline at 60 %', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_opener(), brightness: Brightness.dark));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final pill = find.descendant(
      of: find.byType(KSheetGrip),
      matching: find.byType(DecoratedBox),
    );
    final color =
        (tester.widget<DecoratedBox>(pill).decoration as BoxDecoration).color;
    final scheme = buildKanaruTheme(brightness: Brightness.dark).colorScheme;
    expect(color, scheme.outline.withValues(alpha: 0.6));
  });
}

String _dismissLabel(WidgetTester tester) =>
    MaterialLocalizations.of(tester.element(find.byType(KSheetGrip)))
        .modalBarrierDismissLabel;
