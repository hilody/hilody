import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';
import 'support/scaled_host.dart';

Widget _openButton(void Function(BuildContext) onTap) => Builder(
  builder: (context) =>
      TextButton(onPressed: () => onTap(context), child: const Text('open')),
);

void _resize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
}

void main() {
  group('live height on window resize', () {
    testWidgets(
      'bottom sheet recalculates height across 600 -> 900 -> 300 without errors',
      (tester) async {
        useWindow(tester, const Size(400, 600));
        await tester.pumpWidget(
          scaledHost(
            _openButton(
              (c) => showKSheet<void>(
                c,
                alwaysBottom: true,
                fixedHeight: true,
                maxHeightFraction: 0.85,
                builder: (_) => const SizedBox.expand(key: Key('body')),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(
          tester.getSize(find.byType(BottomSheet)).height,
          closeTo(600 * 0.85, 0.5),
        );

        _resize(tester, const Size(400, 900));
        await tester.pumpAndSettle();
        expect(
          tester.getSize(find.byType(BottomSheet)).height,
          closeTo(900 * 0.85, 0.5),
        );
        expect(tester.takeException(), isNull);

        _resize(tester, const Size(400, 300));
        await tester.pumpAndSettle();
        expect(
          tester.getSize(find.byType(BottomSheet)).height,
          closeTo(300 * 0.85, 0.5),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'layered menu (!keyboardAware) stays capped at 85 % and resizes live',
      (tester) async {
        useWindow(tester, const Size(400, 600));
        final rows = [
          for (var i = 0; i < 40; i++) KMenuRow(title: 'Row $i', onTap: () {}),
        ];
        await tester.pumpWidget(
          scaledHost(
            _openButton(
              (c) => showKLayeredMenu(
                c,
                root: KMenuPage(title: 'Menu', groups: [rows]),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(
          tester.getSize(find.byType(BottomSheet)).height,
          closeTo(600 * 0.85, 1.0),
        );

        _resize(tester, const Size(400, 900));
        await tester.pumpAndSettle();
        final tallHeight = tester.getSize(find.byType(BottomSheet)).height;
        expect(tallHeight, greaterThan(600 * 0.85 + 10));
        expect(tallHeight, lessThanOrEqualTo(900 * 0.85 + 0.5));
        expect(tester.takeException(), isNull);

        _resize(tester, const Size(400, 300));
        await tester.pumpAndSettle();
        expect(
          tester.getSize(find.byType(BottomSheet)).height,
          lessThanOrEqualTo(300 * 0.85 + 0.5),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'dialog card recalculates height across 600 -> 900 -> 300 without errors',
      (tester) async {
        useWindow(tester, const Size(700, 600));
        await tester.pumpWidget(
          scaledHost(
            _openButton(
              (c) => showKSheet<void>(
                c,
                fixedHeight: true,
                maxHeightFraction: 0.85,
                builder: (_) => const SizedBox(
                  key: Key('body'),
                  width: 300,
                  child: Text('dialog'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        Finder card() => find
            .descendant(
              of: find.byType(Dialog),
              matching: find.byType(Material),
            )
            .first;
        expect(tester.getSize(card()).height, closeTo(600 * 0.85, 0.5));

        _resize(tester, const Size(700, 900));
        await tester.pumpAndSettle();
        expect(tester.getSize(card()).height, closeTo(900 * 0.85, 0.5));
        expect(tester.takeException(), isNull);

        _resize(tester, const Size(700, 300));
        await tester.pumpAndSettle();
        expect(
          tester.getSize(card()).height,
          lessThanOrEqualTo(300 * 0.85 + 0.5),
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('bottom sheet horizontal width cap', () {
    Finder sheetSurface() => find
        .descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(Material),
        )
        .first;

    testWidgets('900x700 caps BottomSheet at KLayout.sheet (640) centred', (
      tester,
    ) async {
      useWindow(tester, const Size(900, 700));
      await tester.pumpWidget(
        scaledHost(
          _openButton(
            (c) => showKSheet<void>(
              c,
              alwaysBottom: true,
              builder: (_) => const SizedBox(height: 120, child: Text('wide')),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final rect = tester.getRect(sheetSurface());
      expect(rect.width, closeTo(KLayout.sheet, 0.5));
      expect(rect.left, closeTo((900 - KLayout.sheet) / 2, 0.5));
      expect(rect.right, closeTo(900 - (900 - KLayout.sheet) / 2, 0.5));
    });

    testWidgets('400x700 fills the full 400 width', (tester) async {
      useWindow(tester, const Size(400, 700));
      await tester.pumpWidget(
        scaledHost(
          _openButton(
            (c) => showKSheet<void>(
              c,
              alwaysBottom: true,
              builder: (_) =>
                  const SizedBox(height: 120, child: Text('narrow')),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final rect = tester.getRect(sheetSurface());
      expect(rect.width, closeTo(400, 0.5));
      expect(rect.left, 0);
    });
  });

  group('zero floor on extreme sizes', () {
    testWidgets(
      'overlay box height under 48 dp does not throw negative constraints',
      (tester) async {
        useWindow(tester, const Size(700, 600));
        await tester.pumpWidget(
          scaledHost(
            _openButton(
              (c) => showKOverlayPage<void>(
                c,
                title: 'Info',
                closeTooltip: 'Close',
                builder: (_) => const SizedBox.shrink(),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        _resize(tester, const Size(700, 40));
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'bottom sheet floors available height at 0 when keyboard exceeds cap',
      (tester) async {
        useWindow(tester, const Size(400, 400));
        tester.view.viewInsets = const FakeViewPadding(bottom: 380);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpWidget(
          scaledHost(
            _openButton(
              (c) => showKSheet<void>(
                c,
                alwaysBottom: true,
                builder: (_) => const SizedBox.shrink(),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'KSheetLazyList floors height at 0 when keyboard exceeds window',
      (tester) async {
        useWindow(tester, const Size(400, 300));
        tester.view.viewInsets = const FakeViewPadding(bottom: 400);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpWidget(
          MaterialApp(
            theme: buildHilodyTheme(brightness: Brightness.light),
            home: Scaffold(
              resizeToAvoidBottomInset: false,
              body: KSheetLazyList(
                itemCount: 5,
                itemBuilder: (_, i) => Text('row $i'),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.byType(ListView)).height, 0);
      },
    );
  });
}
