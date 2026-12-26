import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/plugins/domain/package/skin_warning.dart';
import 'package:hilody/src/screens/skins/preview/skin_warnings_sheet.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

SkinWarnings _sampleWarnings() {
  final collector = SkinWarningCollector()
    ..add(
      const SkinWarning(
        path: 'seekbar.height',
        problem: SkinWarningProblem.outOfRange,
        min: 0,
        max: 16,
        fallback: SkinWarningFallback.value,
        replacement: 16,
      ),
    )
    ..add(
      const SkinWarning(
        path: 'lyrics',
        problem: SkinWarningProblem.unsupportedPart,
        part: 'lyrics',
        fallback: SkinWarningFallback.dropped,
      ),
    );
  return collector.build();
}

/// Keeps [child] mounted in the element tree without attaching its render box,
/// so `kAnchorRectOf` returns null while `FormFactor` and `Navigator` resolve.
class _UnattachedChildHost extends SingleChildRenderObjectWidget {
  const _UnattachedChildHost({required super.child});

  @override
  SingleChildRenderObjectElement createElement() =>
      _UnattachedHostElement(this);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderEmptyBox();
}

class _UnattachedHostElement extends SingleChildRenderObjectElement {
  _UnattachedHostElement(super.widget);

  @override
  void insertRenderObjectChild(RenderObject child, Object? slot) {}

  @override
  void moveRenderObjectChild(
    RenderObject child,
    Object? oldSlot,
    Object? newSlot,
  ) {}

  @override
  void removeRenderObjectChild(RenderObject child, Object? slot) {}
}

class _RenderEmptyBox extends RenderBox {
  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.smallest;
}

void main() {
  testWidgets(
    'desktop SkinWarningsRow without anchor rect opens a dialog with dialog '
    'padding',
    (tester) async {
      tester.view.physicalSize = const Size(1300, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildHilodyTheme(brightness: Brightness.light),
          home: Scaffold(
            body: _UnattachedChildHost(
              child: SkinWarningsRow(warnings: _sampleWarnings()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final rowInk = tester.widget<InkWell>(
        find.descendant(
          of: find.byType(SkinWarningsRow),
          matching: find.byType(InkWell),
        ),
      );
      rowInk.onTap!();
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      expect(
        find.byWidgetPredicate((w) => w is Material && w.elevation == 3),
        findsNothing,
      );
      expect(
        find.text('seekbar.height: out of range (0–16), using 16'),
        findsOneWidget,
      );
      expect(
        find.text('lyrics: needs a newer app, dropped lyrics'),
        findsOneWidget,
      );
      final scroll = tester.widget<SingleChildScrollView>(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byType(SingleChildScrollView),
        ),
      );
      expect(scroll.padding, const EdgeInsets.all(KSpace.x4));
    },
  );
}
