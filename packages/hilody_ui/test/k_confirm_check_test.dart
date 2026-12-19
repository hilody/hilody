import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/finders.dart';
import 'support/host.dart';
import 'support/scaled_host.dart';

const _row = 'Bỏ luôn khỏi thư viện';
const _normal = 'Bỏ yêu thích';
const _checked = 'Bỏ khỏi thư viện';
const _subtitle =
    'Những bài hát cho một ngày mưa, Nhạc cuối tuần và 3 playlist khác';

void main() {
  late Future<({bool checked})?> result;

  Future<void> open(
    WidgetTester tester, {
    bool destructive = false,
    bool destructiveWhenChecked = false,
    bool initial = false,
    bool reducedMotion = false,
    double scale = 1,
    String? subtitle,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: reducedMotion,
            textScaler: TextScaler.linear(scale),
          ),
          child: child!,
        ),
        home: const Scaffold(body: Text('Home')),
      ),
    );
    result = confirmWithCheck(
      tester.element(find.text('Home')),
      title: 'Bỏ khỏi Yêu thích?',
      message: 'Bài hát trực tuyến',
      details: 'Chi tiết',
      checkLabel: _row,
      checkSubtitle: subtitle,
      confirmLabel: _normal,
      confirmLabelChecked: _checked,
      destructive: destructive,
      destructiveWhenChecked: destructiveWhenChecked,
      initial: initial,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('row toggles checkbox semantics, label and conditional danger', (
    tester,
  ) async {
    await open(tester, destructiveWhenChecked: true, subtitle: _subtitle);
    void expectState(bool checked) {
      expect(
        byCheckState(checked ? KCheckState.on : KCheckState.off),
        findsOneWidget,
      );
      expect(
        tester.getSemantics(find.text(_row)),
        isSemantics(hasCheckedState: true, isChecked: checked),
      );
      expect(find.text(_normal), checked ? findsNothing : findsOneWidget);
      expect(find.text(_checked), checked ? findsOneWidget : findsNothing);
      expect(
        find.byType(KDestructiveButton),
        checked ? findsOneWidget : findsNothing,
      );
    }

    expectState(false);
    await tester.tap(find.text(_subtitle));
    await tester.pumpAndSettle();
    expectState(true);
    await tester.tap(find.text(_row));
    await tester.pumpAndSettle();
    expectState(false);
  });

  testWidgets('default confirmation returns unchecked', (tester) async {
    await open(tester);
    await tester.tap(find.text(_normal));
    await tester.pumpAndSettle();
    expect(await result, (checked: false));
  });

  testWidgets('initial check alone does not imply danger', (tester) async {
    await open(tester, initial: true);
    expect(byCheckState(KCheckState.on), findsOneWidget);
    expect(find.byType(KDestructiveButton), findsNothing);
    await tester.tap(find.text(_checked));
    await tester.pumpAndSettle();
    expect(await result, (checked: true));
  });

  for (final dismissal in ['Cancel', 'scrim', 'Escape', 'Back']) {
    testWidgets('$dismissal discards the check', (tester) async {
      await open(tester, initial: true);
      switch (dismissal) {
        case 'Cancel':
          await tester.tap(find.text('Cancel'));
        case 'scrim':
          await tester.tapAt(const Offset(5, 5));
        case 'Escape':
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        case 'Back':
          await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();
      expect(find.text(_row), findsNothing);
      expect(await result, isNull);
    });
  }

  testWidgets(
    'destructive confirmation starts on Cancel and stays destructive',
    (tester) async {
      await open(tester, destructive: true);
      expect(
        Focus.of(tester.element(find.text('Cancel'))).hasPrimaryFocus,
        isTrue,
      );
      expect(find.byType(KDestructiveButton), findsOneWidget);
      await tester.tap(find.text(_row));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(KDestructiveButton, _checked), findsOneWidget);
    },
  );

  for (final reduced in [false, true]) {
    testWidgets(
      'Tab moves from Cancel to row to confirm, Space and Enter toggle (reduced motion $reduced)',
      (tester) async {
        await open(
          tester,
          destructiveWhenChecked: true,
          reducedMotion: reduced,
        );
        Future<void> press(LogicalKeyboardKey key) async {
          await tester.sendKeyEvent(key);
          await tester.pumpAndSettle();
        }

        expect(
          Focus.of(tester.element(find.text('Cancel'))).hasPrimaryFocus,
          isTrue,
        );
        await press(LogicalKeyboardKey.tab);
        await press(LogicalKeyboardKey.space);
        expect(byCheckState(KCheckState.on), findsOneWidget);
        await press(LogicalKeyboardKey.enter);
        expect(byCheckState(KCheckState.off), findsOneWidget);
        await press(LogicalKeyboardKey.space);
        await press(LogicalKeyboardKey.tab);
        await press(LogicalKeyboardKey.enter);
        expect(await result, (checked: true));
      },
    );
  }
  testWidgets('reduced motion leaves no ticker after toggling', (tester) async {
    await open(tester, reducedMotion: true);
    tester.widget<SelectionRow>(find.byType(SelectionRow)).onTap!();
    await tester.pump();
    expect(byCheckState(KCheckState.on), findsOneWidget);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('long text at 200% scrolls with stacked actions', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 720);
    addTearDown(tester.view.reset);
    await open(tester, initial: true, scale: 2, subtitle: _subtitle);
    expect(tester.takeException(), isNull);
    expect(find.text('Chi tiết'), findsOneWidget);
    await tester.ensureVisible(find.text(_subtitle));
    await tester.pumpAndSettle();
    expect(find.text(_subtitle).hitTestable(), findsOneWidget);
    expect(
      tester.getBottomLeft(find.text('Cancel')).dy,
      lessThan(tester.getTopLeft(find.text(_checked)).dy),
    );
    await tester.tap(find.text(_checked));
    await tester.pumpAndSettle();
    expect(await result, (checked: true));
  });

  group('card width', () {
    Future<double> measureCardWidth(WidgetTester tester, Size size) async {
      useWindow(tester, size);
      await tester.pumpWidget(
        scaledHost(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => confirmWithCheck(
                context,
                title: 'Bỏ khỏi Yêu thích?',
                message: 'Bài hát trực tuyến',
                checkLabel: _row,
                confirmLabel: _normal,
                confirmLabelChecked: _checked,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return tester
          .getSize(
            find
                .descendant(
                  of: find.byType(Dialog),
                  matching: find.byType(Material),
                )
                .first,
          )
          .width;
    }

    testWidgets('wide window keeps the confirm card at KLayout.dialog', (
      tester,
    ) async {
      expect(
        await measureCardWidth(tester, const Size(1300, 900)),
        KLayout.dialog,
      );
    });

    testWidgets(
      'narrow window clamps the confirm card to window minus insets',
      (tester) async {
        expect(await measureCardWidth(tester, const Size(360, 800)), 312);
      },
    );
  });
}
