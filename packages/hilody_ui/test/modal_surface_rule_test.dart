import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'collections/k_folder_picker_support.dart';
import 'support/host.dart';
import 'support/scaled_host.dart';

const _pickerOptions = [
  SelectionOption<int>(value: 1, title: Text('One')),
  SelectionOption<int>(value: 2, title: Text('Two')),
];

KMenuPage _menuPage() => KMenuPage(
  groups: [
    [KMenuRow(title: 'Play', onTap: () {})],
  ],
);

List<KSliderSpec> _sliders() => [
  KStopSliderSpec<int>(
    stops: const [0, 50, 100],
    value: 50,
    liveLabel: (v) => '$v %',
    minLabel: '0 %',
    maxLabel: '100 %',
    onCommitted: (_) {},
  ),
];

Widget _trigger(
  GlobalKey? anchor,
  void Function(BuildContext context, GlobalKey? anchor) open,
) => Align(
  alignment: Alignment.topLeft,
  child: Builder(
    builder: (context) => TextButton(
      key: anchor,
      onPressed: () => open(context, anchor),
      child: const Text('open'),
    ),
  ),
);

Finder _anchoredPanelSurface() => find.descendant(
  of: find.byType(CustomSingleChildLayout),
  matching: find.byWidgetPredicate((w) => w is Material && w.elevation == 3),
);

({Rect row, Rect tint, BorderRadius radius}) _measureSelectedRowTint(
  WidgetTester tester,
  String title,
) {
  final row = find.widgetWithText(SelectionRow, title);
  final tint = find.descendant(
    of: row,
    matching: find.byType(AnimatedContainer),
  );
  final shape =
      (tester.widget<AnimatedContainer>(tint).decoration! as ShapeDecoration)
              .shape
          as RoundedRectangleBorder;
  return (
    row: tester.getRect(row),
    tint: tester.getRect(tint),
    radius: shape.borderRadius as BorderRadius,
  );
}

void main() {
  final surfaces =
      <
        ({
          String name,
          bool supportsAnchor,
          void Function(BuildContext context, GlobalKey? anchor) open,
        })
      >[
        (
          name: 'showKSheet',
          supportsAnchor: false,
          open: (c, _) => showKSheet<void>(
            c,
            builder: (_) => const Padding(
              padding: EdgeInsets.all(KSpace.x4),
              child: Text('Sheet body'),
            ),
          ),
        ),
        (
          name: 'showSelectionPicker',
          supportsAnchor: true,
          open: (c, anchor) => showSelectionPicker<int>(
            c,
            options: _pickerOptions,
            selected: 1,
            title: const Text('Pick one'),
            anchor: anchor,
          ),
        ),
        (
          name: 'showMultiSelectionPicker',
          supportsAnchor: true,
          open: (c, anchor) => showMultiSelectionPicker<int>(
            c,
            title: const Text('Pick many'),
            options: _pickerOptions,
            initial: const {1},
            cancelLabel: 'Cancel',
            confirmLabel: (_) => 'Save',
            anchor: anchor,
          ),
        ),
        (
          name: 'showSliderSheet',
          supportsAnchor: true,
          open: (c, anchor) => showSliderSheet(
            c,
            title: const Text('Level'),
            sliders: _sliders(),
            anchor: anchor,
          ),
        ),
        (
          name: 'showKLayeredMenu',
          supportsAnchor: false,
          open: (c, _) => showKLayeredMenu(c, root: _menuPage()),
        ),
        (
          name: 'showKFolderPicker',
          supportsAnchor: false,
          open: (c, _) => showKFolderPicker(
            c,
            source: SyncSource(),
            texts: folderTexts,
            primaryLabel: (l) => 'Use ${l.title}',
            primaryEnabled: (l) => l.id != 'all',
          ),
        ),
      ];

  group('surface matrix', () {
    for (final surface in surfaces) {
      for (final (label, size) in [
        ('mobile portrait 400x800', const Size(400, 800)),
        ('mobile landscape 800x392', const Size(800, 392)),
      ]) {
        testWidgets('${surface.name} on $label opens a BottomSheet', (
          tester,
        ) async {
          useWindow(tester, size);
          final anchor = surface.supportsAnchor ? GlobalKey() : null;
          await tester.pumpWidget(scaledHost(_trigger(anchor, surface.open)));
          await tester.tap(find.text('open'));
          await tester.pumpAndSettle();
          expect(find.byType(BottomSheet), findsOneWidget);
          expect(find.byType(Dialog), findsNothing);
          expect(_anchoredPanelSurface(), findsNothing);
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('${surface.name} on desktop 1300x800 without anchor opens a '
          'Dialog', (tester) async {
        useWindow(tester, const Size(1300, 800));
        await tester.pumpWidget(scaledHost(_trigger(null, surface.open)));
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsOneWidget);
        expect(find.byType(BottomSheet), findsNothing);
        expect(tester.takeException(), isNull);
      });

      if (surface.supportsAnchor) {
        testWidgets('${surface.name} on desktop 1300x800 with anchor opens an '
            'anchored panel', (tester) async {
          useWindow(tester, const Size(1300, 800));
          final anchor = GlobalKey();
          await tester.pumpWidget(scaledHost(_trigger(anchor, surface.open)));
          await tester.tap(find.text('open'));
          await tester.pumpAndSettle();
          expect(_anchoredPanelSurface(), findsOneWidget);
          expect(find.byType(BottomSheet), findsNothing);
          expect(find.byType(Dialog), findsNothing);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('row tint edges', () {
    final pickers =
        <
          ({
            String name,
            void Function(BuildContext context, GlobalKey? anchor) open,
          })
        >[
          (
            name: 'showSelectionPicker',
            open: (c, anchor) => showSelectionPicker<int>(
              c,
              options: _pickerOptions,
              selected: 1,
              title: const Text('Pick one'),
              anchor: anchor,
            ),
          ),
          (
            name: 'showMultiSelectionPicker',
            open: (c, anchor) => showMultiSelectionPicker<int>(
              c,
              title: const Text('Pick many'),
              options: _pickerOptions,
              initial: const {1},
              cancelLabel: 'Cancel',
              confirmLabel: (_) => 'Save',
              anchor: anchor,
            ),
          ),
        ];

    for (final picker in pickers) {
      for (final (label, size) in [
        ('mobile portrait 400x800', const Size(400, 800)),
        ('mobile landscape 800x392', const Size(800, 392)),
      ]) {
        testWidgets(
          '${picker.name} on $label uses full-bleed square row tint',
          (tester) async {
            useWindow(tester, size);
            await tester.pumpWidget(scaledHost(_trigger(null, picker.open)));
            await tester.tap(find.text('open'));
            await tester.pumpAndSettle();
            final m = _measureSelectedRowTint(tester, 'One');
            expect(m.tint.left, closeTo(m.row.left, 0.5));
            expect(m.tint.right, closeTo(m.row.right, 0.5));
            expect(m.radius, BorderRadius.zero);
          },
        );
      }

      testWidgets('${picker.name} on desktop dialog uses rounded inset tint', (
        tester,
      ) async {
        useWindow(tester, const Size(1300, 800));
        await tester.pumpWidget(scaledHost(_trigger(null, picker.open)));
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        final m = _measureSelectedRowTint(tester, 'One');
        expect(m.tint.left - m.row.left, greaterThanOrEqualTo(KSpace.x2));
        expect(m.row.right - m.tint.right, greaterThanOrEqualTo(KSpace.x2));
        expect(m.radius.topLeft.x, greaterThan(0));
      });

      testWidgets('${picker.name} on desktop panel uses rounded inset tint', (
        tester,
      ) async {
        useWindow(tester, const Size(1300, 800));
        final anchor = GlobalKey();
        await tester.pumpWidget(scaledHost(_trigger(anchor, picker.open)));
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        final m = _measureSelectedRowTint(tester, 'One');
        expect(m.tint.left - m.row.left, greaterThanOrEqualTo(KSpace.x2));
        expect(m.row.right - m.tint.right, greaterThanOrEqualTo(KSpace.x2));
        expect(m.radius.topLeft.x, greaterThan(0));
      });
    }
  });
}
