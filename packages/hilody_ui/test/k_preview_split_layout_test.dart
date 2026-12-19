import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const stageKey = Key('stage');
  const panelKey = Key('panel');

  Future<bool?> pumpLayout(
    WidgetTester tester, {
    required Size size,
    double headerHeight = 0,
    double panelContentHeight = 600,
  }) async {
    bool? observedSideBySide;
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        home: MediaQuery(
          data: MediaQueryData(size: size),
          child: Material(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (headerHeight > 0) SizedBox(height: headerHeight),
                Expanded(
                  child: KPreviewSplitLayout(
                    stage: const SizedBox.expand(
                      key: stageKey,
                      child: ColoredBox(color: Color(0xFF112233)),
                    ),
                    panel: Builder(
                      key: panelKey,
                      builder: (context) {
                        observedSideBySide = KPreviewSplitLayout.isSideBySideOf(
                          context,
                        );
                        return SingleChildScrollView(
                          child: SizedBox(
                            height: panelContentHeight,
                            child: const Align(
                              alignment: Alignment.bottomCenter,
                              child: Text('Panel bottom'),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return observedSideBySide;
  }

  testWidgets(
    '915x412 phone landscape uses side-by-side split with stage >= min height, no overlap, and scrollable panel',
    (tester) async {
      final sideBySide = await pumpLayout(
        tester,
        size: const Size(915, 412),
        headerHeight: KLayout.minTarget,
      );

      final stageRect = tester.getRect(find.byKey(stageKey));
      final panelRect = tester.getRect(find.byKey(panelKey));

      expect(sideBySide, isTrue);
      expect(stageRect.right, lessThanOrEqualTo(panelRect.left + 0.01));
      expect((stageRect.top - panelRect.top).abs(), lessThan(1));
      expect(stageRect.overlaps(panelRect), isFalse);
      expect(
        stageRect.height,
        greaterThanOrEqualTo(KPreviewSplitLayout.defaultMinStageHeight),
      );
      expect(
        panelRect.width,
        closeTo(KPreviewSplitLayout.defaultDesktopPanelWidth, 0.01),
      );

      // Panel scrolls vertically to reveal content taller than the landscape viewport.
      final scrollable = find.descendant(
        of: find.byKey(panelKey),
        matching: find.byType(Scrollable),
      );
      expect(scrollable, findsOneWidget);
      await tester.drag(scrollable, const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.text('Panel bottom')).bottom,
        lessThanOrEqualTo(panelRect.bottom + 0.01),
      );
    },
  );

  testWidgets(
    'narrower phone landscape (640x360) shrinks panel width so stage keeps room without overlap',
    (tester) async {
      final sideBySide = await pumpLayout(
        tester,
        size: const Size(640, 360),
        headerHeight: KLayout.minTarget,
      );

      final stageRect = tester.getRect(find.byKey(stageKey));
      final panelRect = tester.getRect(find.byKey(panelKey));

      expect(sideBySide, isTrue);
      expect(stageRect.right, lessThanOrEqualTo(panelRect.left + 0.01));
      expect(stageRect.overlaps(panelRect), isFalse);
      expect(
        stageRect.height,
        greaterThanOrEqualTo(KPreviewSplitLayout.defaultMinStageHeight),
      );
      expect(
        panelRect.width,
        lessThan(KPreviewSplitLayout.defaultDesktopPanelWidth),
      );
      expect(
        panelRect.width,
        closeTo(640 * KPreviewSplitLayout.compactSplitPanelMaxFraction, 0.01),
      );
    },
  );

  testWidgets('412x915 phone portrait stays stacked with no overlap', (
    tester,
  ) async {
    final sideBySide = await pumpLayout(
      tester,
      size: const Size(412, 915),
      headerHeight: KLayout.minTarget,
    );

    final stageRect = tester.getRect(find.byKey(stageKey));
    final panelRect = tester.getRect(find.byKey(panelKey));

    expect(sideBySide, isFalse);
    expect(stageRect.bottom, lessThanOrEqualTo(panelRect.top + 0.01));
    expect((stageRect.left - panelRect.left).abs(), lessThan(1));
    expect(stageRect.overlaps(panelRect), isFalse);
    expect(
      stageRect.height,
      greaterThanOrEqualTo(KPreviewSplitLayout.defaultMinStageHeight),
    );
  });

  testWidgets(
    '1400x900 desktop layout stays side-by-side with desktop gutter and width',
    (tester) async {
      final sideBySide = await pumpLayout(
        tester,
        size: const Size(1400, 900),
        headerHeight: KLayout.minTargetDesktop,
      );

      final stageRect = tester.getRect(find.byKey(stageKey));
      final panelRect = tester.getRect(find.byKey(panelKey));

      expect(sideBySide, isTrue);
      expect(stageRect.left, closeTo(KLayout.gutterDesktop, 0.01));
      expect(900 - stageRect.bottom, closeTo(KLayout.gutterDesktop, 0.01));
      expect(stageRect.right, lessThanOrEqualTo(panelRect.left + 0.01));
      expect(stageRect.overlaps(panelRect), isFalse);
      expect(
        panelRect.width,
        closeTo(KPreviewSplitLayout.defaultDesktopPanelWidth, 0.01),
      );
    },
  );
}
