import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/finders.dart';
import 'support/host.dart';
import 'support/scaled_host.dart';

const _options = [
  SelectionOption<int>(value: 1, title: Text('One')),
  SelectionOption<int>(value: 2, title: Text('Two')),
  SelectionOption<int>(value: 3, title: Text('Three')),
];

Widget _opener(
  void Function(Future<int?>) onFuture, {
  int? selected = 1,
  Future<bool> Function(int)? confirm,
  SelectionPickerPresentation presentation = SelectionPickerPresentation.auto,
  bool footer = true,
}) => Builder(
  builder: (context) => TextButton(
    onPressed: () => onFuture(
      showSelectionPicker<int>(
        context,
        options: _options,
        selected: selected,
        title: const Text('Pick'),
        confirm: confirm,
        confirmLabel: footer ? 'Confirm' : null,
        cancelLabel: footer ? 'Cancel' : null,
        presentation: presentation,
      ),
    ),
    child: const Text('open'),
  ),
);

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// The dialog's own surface (the Dialog widget itself fills the route).
final _surface = find
    .descendant(of: find.byType(Dialog), matching: find.byType(Material))
    .first;

void main() {
  for (final inset in [0.0, 24.0, 48.0]) {
    testWidgets('sheet at a $inset dp system bar: footer buttons clear it', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      tester.view.padding = FakeViewPadding(bottom: inset);
      tester.view.viewPadding = FakeViewPadding(bottom: inset);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      await tester.pumpWidget(host(_opener((_) {})));
      await _open(tester);
      final confirm = tester.getRect(find.text('Confirm'));
      final cancel = tester.getRect(find.text('Cancel'));
      expect(confirm.bottom, lessThanOrEqualTo(800 - inset));
      expect(cancel.bottom, lessThanOrEqualTo(800 - inset));
    });

    testWidgets('sheet at a $inset dp system bar: the last row clears it', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      tester.view.padding = FakeViewPadding(bottom: inset);
      tester.view.viewPadding = FakeViewPadding(bottom: inset);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      await tester.pumpWidget(host(_opener((_) {}, footer: false)));
      await _open(tester);
      final row = tester.getRect(find.widgetWithText(SelectionRow, 'Three'));
      expect(row.bottom, lessThanOrEqualTo(800 - inset));
    });
  }

  group('footer mode', () {
    testWidgets('sheet stays open while a selection is being saved', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      final gate = Completer<bool>();
      late Future<int?> result;
      await tester.pumpWidget(
        host(
          _opener(
            (future) => result = future,
            presentation: SelectionPickerPresentation.sheet,
            confirm: (_) => gate.future,
          ),
        ),
      );
      await _open(tester);
      await tester.tap(find.text('Two'));
      await tester.pump();
      await tester.tap(find.text('Confirm'));
      await tester.pump();

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.text('Pick'), findsOneWidget, reason: 'Back is blocked');

      await tester.tapAt(const Offset(200, 20));
      await tester.pump();
      expect(find.text('Pick'), findsOneWidget, reason: 'scrim is blocked');

      await tester.dragFrom(const Offset(200, 300), const Offset(0, 500));
      await tester.pumpAndSettle();
      expect(find.text('Pick'), findsOneWidget, reason: 'drag is blocked');

      gate.complete(true);
      await tester.pumpAndSettle();
      expect(await result, 2);
    });

    testWidgets('a tap only selects; confirm resolves the selection', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      late Future<int?> result;
      await tester.pumpWidget(host(_opener((f) => result = f)));
      await _open(tester);
      expect(byCheckState(KCheckState.on), findsOneWidget);

      await tester.tap(find.text('Three'));
      await tester.pumpAndSettle();
      expect(find.text('Pick'), findsOneWidget, reason: 'still open');
      expect(
        find.descendant(
          of: find.widgetWithText(SelectionRow, 'Three'),
          matching: byCheckState(KCheckState.on),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.widgetWithText(SelectionRow, 'One'),
          matching: byCheckState(KCheckState.off),
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(await result, 3);
    });

    testWidgets('the preselected row confirms as it is', (tester) async {
      useWindow(tester, const Size(400, 800));
      late Future<int?> result;
      await tester.pumpWidget(host(_opener((f) => result = f)));
      await _open(tester);
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(await result, 1);
    });

    testWidgets('cancel resolves to null', (tester) async {
      useWindow(tester, const Size(400, 800));
      late Future<int?> result;
      await tester.pumpWidget(host(_opener((f) => result = f)));
      await _open(tester);
      await tester.tap(find.text('Two'));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await result, isNull);
    });

    testWidgets('confirm is off while nothing is selected', (tester) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(host(_opener((_) {}, selected: null)));
      await _open(tester);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tester.tap(find.text('Two'));
      await tester.pump();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );
    });

    testWidgets('confirm: false keeps it open with the same selection', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      late Future<int?> result;
      final asked = <int>[];
      await tester.pumpWidget(
        host(
          _opener(
            (f) => result = f,
            confirm: (v) async {
              asked.add(v);
              return asked.length > 1;
            },
          ),
        ),
      );
      await _open(tester);
      await tester.tap(find.text('Two'));
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(asked, [2]);
      expect(find.text('Pick'), findsOneWidget);
      expect(
        find.descendant(
          of: find.widgetWithText(SelectionRow, 'Two'),
          matching: byCheckState(KCheckState.on),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(await result, 2);
    });

    testWidgets('without labels a tap still chooses and closes', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      late Future<int?> result;
      await tester.pumpWidget(host(_opener((f) => result = f, footer: false)));
      await _open(tester);
      expect(find.text('Confirm'), findsNothing);
      await tester.tap(find.text('Two'));
      await tester.pumpAndSettle();
      expect(await result, 2);
    });
  });

  group('presentation', () {
    testWidgets('auto on mobile is a sheet', (tester) async {
      useWindow(tester, const Size(360, 800));
      await tester.pumpWidget(host(_opener((_) {})));
      await _open(tester);
      expect(find.byType(BottomSheet), findsOneWidget);
    });

    testWidgets('dialog on mobile is a centred dialog at most 440 wide', (
      tester,
    ) async {
      useWindow(tester, const Size(360, 800));
      await tester.pumpWidget(
        host(_opener((_) {}, presentation: SelectionPickerPresentation.dialog)),
      );
      await _open(tester);
      expect(find.byType(BottomSheet), findsNothing);
      final rect = tester.getRect(_surface);
      expect(rect.width, lessThanOrEqualTo(KLayout.dialog));
      expect(rect.center.dx, closeTo(180, 0.5));
      expect(rect.center.dy, closeTo(400, 40));
    });

    testWidgets('dialog on desktop is the same dialog', (tester) async {
      useWindow(tester, const Size(1300, 800));
      await tester.pumpWidget(
        host(_opener((_) {}, presentation: SelectionPickerPresentation.dialog)),
      );
      await _open(tester);
      expect(tester.getSize(_surface).width, KLayout.dialog);
    });
  });

  group('link footer action', () {
    Widget linkOpener(
      void Function(Future<int?>) onFuture, {
      required Future<SelectionActionResult> Function(BuildContext) onPressed,
      GlobalKey? anchor,
    }) => Builder(
      builder: (context) => TextButton(
        key: anchor,
        onPressed: () => onFuture(
          showSelectionPicker<int>(
            context,
            options: _options,
            selected: 1,
            title: const Text('Accounts'),
            anchor: anchor,
            anchorAlign: KAnchorAlign.end,
            footerAction: SelectionPickerAction.link(
              label: 'Manage accounts (3)',
              onPressed: onPressed,
            ),
          ),
        ),
        child: const Text('open'),
      ),
    );

    testWidgets('mobile sheet: link row runs action and closes', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      final handle = tester.ensureSemantics();
      var ran = 0;
      late Future<int?> result;
      await tester.pumpWidget(
        host(
          linkOpener(
            (f) => result = f,
            onPressed: (_) async {
              ran++;
              return const SelectionActionResult.close();
            },
          ),
        ),
      );
      await _open(tester);
      expect(find.text('Manage accounts (3)'), findsOneWidget);
      expect(find.byType(PickerFooter), findsNothing);
      expect(
        tester.getSemantics(find.text('Manage accounts (3)')),
        isSemantics(isButton: true, isEnabled: true, hasEnabledState: true),
      );
      // Full-width bottom sheet row, >= 48 dp tall.
      final row = tester.getRect(
        find.ancestor(
          of: find.text('Manage accounts (3)'),
          matching: find.byType(InkWell),
        ),
      );
      expect(row.width, greaterThanOrEqualTo(360));
      expect(row.height, greaterThanOrEqualTo(KLayout.minTarget));
      await tester.tap(find.text('Manage accounts (3)'));
      await tester.pumpAndSettle();
      expect(ran, 1);
      expect(await result, isNull);
      expect(find.text('Accounts'), findsNothing);
      handle.dispose();
    });

    testWidgets(
      'desktop anchored panel: link row fits and disables while busy',
      (tester) async {
        useWindow(tester, const Size(1400, 900));
        final handle = tester.ensureSemantics();
        final anchor = GlobalKey();
        final gate = Completer<SelectionActionResult>();
        var calls = 0;
        await tester.pumpWidget(
          host(
            Align(
              alignment: Alignment.topRight,
              child: linkOpener(
                (_) {},
                anchor: anchor,
                onPressed: (_) {
                  calls++;
                  return gate.future;
                },
              ),
            ),
          ),
        );
        await _open(tester);
        expect(find.text('Manage accounts (3)'), findsOneWidget);
        await tester.tap(find.text('Manage accounts (3)'));
        await tester.pump();
        expect(calls, 1);
        // Busy disables the link row and blocks repeat taps.
        expect(
          tester.getSemantics(find.text('Manage accounts (3)')),
          isSemantics(isButton: true, isEnabled: false, hasEnabledState: true),
        );
        await tester.tap(find.text('Manage accounts (3)'));
        await tester.pump();
        expect(calls, 1);
        gate.complete(const SelectionActionResult.close());
        await tester.pumpAndSettle();
        expect(find.text('Accounts'), findsNothing);
        handle.dispose();
      },
    );

    testWidgets('desktop anchored picker preserves default leading icon size', (
      tester,
    ) async {
      useWindow(tester, const Size(1400, 900));
      final anchor = GlobalKey();
      double? observedSize;
      await tester.pumpWidget(
        host(
          Align(
            alignment: Alignment.topRight,
            child: Builder(
              builder: (context) => TextButton(
                key: anchor,
                onPressed: () => showSelectionPicker<int>(
                  context,
                  anchor: anchor,
                  selected: 1,
                  options: [
                    SelectionOption<int>(
                      value: 1,
                      leading: Builder(
                        builder: (ctx) {
                          observedSize = IconTheme.of(ctx).size;
                          return const Icon(KIcons.folders);
                        },
                      ),
                      title: const Text('Music'),
                    ),
                  ],
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await _open(tester);
      expect(observedSize, KIconSize.md);
    });

    testWidgets(
      'footer action covered before finishing does not pop the cover',
      (tester) async {
        useWindow(tester, const Size(400, 800));
        final gate = Completer<SelectionActionResult>();
        late BuildContext rootContext;
        await tester.pumpWidget(
          scaledHost(
            Builder(
              builder: (context) {
                rootContext = context;
                return linkOpener((_) {}, onPressed: (_) => gate.future);
              },
            ),
          ),
        );
        await _open(tester);
        await tester.tap(find.text('Manage accounts (3)'));
        await tester.pump();
        // Another route covers the picker while the footer action is awaiting.
        Navigator.of(rootContext).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Cover route')),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Cover route'), findsOneWidget);

        gate.complete(const SelectionActionResult.close());
        await tester.pumpAndSettle();
        expect(
          find.text('Cover route'),
          findsOneWidget,
          reason: 'finishing while covered must not pop the covering route',
        );

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Cover route'), findsNothing);
        expect(
          find.text('Accounts'),
          findsNothing,
          reason: 'deferred close runs once uncovered',
        );
      },
    );

    testWidgets(
      'confirm completing after dismissal started does not pop route below',
      (tester) async {
        useWindow(tester, const Size(400, 800));
        final gate = Completer<bool>();
        late BuildContext navContext;
        await tester.pumpWidget(
          scaledHost(
            Builder(
              builder: (context) {
                navContext = context;
                return const Text('Base route');
              },
            ),
          ),
        );
        Navigator.of(navContext).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              body: Column(
                children: [
                  const Text('Second route'),
                  _opener((_) {}, confirm: (_) => gate.future),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _open(tester);
        await tester.tap(find.text('Confirm'));
        await tester.pump();
        // User-initiated dismiss (Back/scrim/drag/Esc) is blocked while busy,
        // so simulate a programmatic route pop while confirm is still running;
        // one frame into the exit transition the picker is still mounted.
        Navigator.of(navContext).pop();
        await tester.pump(const Duration(milliseconds: 20));
        gate.complete(true);
        await tester.pumpAndSettle();
        expect(find.text('Second route'), findsOneWidget);
      },
    );

    testWidgets('close button is disabled while confirm is running', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      final gate = Completer<bool>();
      late Future<int?> result;
      await tester.pumpWidget(
        scaledHost(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => result = showSelectionPicker<int>(
                context,
                options: _options,
                selected: 1,
                title: const Text('Pick'),
                closeTooltip: 'Close',
                confirm: (_) => gate.future,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await _open(tester);
      await tester.tap(find.text('Two'));
      await tester.pump();
      await tester.tap(byIconButton('Close'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(
        find.text('Pick'),
        findsOneWidget,
        reason: 'close button must not dismiss while busy',
      );
      gate.complete(true);
      await tester.pumpAndSettle();
      expect(await result, 2);
    });

    for (final (label, size, useAnchor, scrimTap) in [
      ('mobile sheet', const Size(400, 800), false, const Offset(200, 20)),
      ('desktop dialog', const Size(1300, 800), false, const Offset(10, 10)),
      (
        'desktop anchored panel',
        const Size(1300, 800),
        true,
        const Offset(1290, 790),
      ),
    ]) {
      testWidgets(
        'busy confirm blocks all dismissals and unlocks after error ($label)',
        (tester) async {
          useWindow(tester, size);
          final anchor = useAnchor ? GlobalKey() : null;
          final gate = Completer<bool>();
          late Future<int?> result;

          await tester.pumpWidget(
            scaledHost(
              Align(
                alignment: Alignment.topLeft,
                child: Builder(
                  builder: (context) => TextButton(
                    key: anchor,
                    onPressed: () => result = showSelectionPicker<int>(
                      context,
                      options: _options,
                      selected: 1,
                      title: const Text('Pick'),
                      anchor: anchor,
                      closeTooltip: 'Close',
                      errorText: 'Save failed',
                      confirm: (_) => gate.future,
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          );
          await _open(tester);
          if (useAnchor) {
            expect(find.byType(CustomSingleChildLayout), findsWidgets);
            expect(find.byType(Dialog), findsNothing);
            expect(find.byType(BottomSheet), findsNothing);
          } else if (size.width >= 1200) {
            expect(find.byType(Dialog), findsOneWidget);
          } else {
            expect(find.byType(BottomSheet), findsOneWidget);
          }

          await tester.tap(find.text('Two'));
          await tester.pump();

          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(find.text('Pick'), findsOneWidget, reason: 'Back');

          await tester.tapAt(scrimTap);
          await tester.pumpAndSettle();
          expect(find.text('Pick'), findsOneWidget, reason: 'scrim tap');

          if (size.width < 1200) {
            await tester.drag(find.text('Pick'), const Offset(0, 400));
            await tester.pumpAndSettle();
            expect(find.text('Pick'), findsOneWidget, reason: 'drag');

            await tester.fling(find.text('Pick'), const Offset(0, 600), 1800);
            await tester.pumpAndSettle();
            expect(find.text('Pick'), findsOneWidget, reason: 'fling');
          }

          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(find.text('Pick'), findsOneWidget, reason: 'Esc');

          await tester.tap(byIconButton('Close'), warnIfMissed: false);
          await tester.pumpAndSettle();
          expect(find.text('Pick'), findsOneWidget, reason: 'close button');

          // Saving fails with an error: picker stays open, shows error, and
          // unlocks dismissal.
          gate.completeError(StateError('disk full'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isA<StateError>());
          expect(find.text('Save failed'), findsOneWidget);
          expect(find.text('Pick'), findsOneWidget);

          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(find.text('Pick'), findsNothing);
          expect(await result, isNull);
        },
      );
    }

    testWidgets('busy confirm unlocks dismissal after returning false', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      final gate = Completer<bool>();
      late Future<int?> result;
      await tester.pumpWidget(
        scaledHost(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => result = showSelectionPicker<int>(
                context,
                options: _options,
                selected: 1,
                title: const Text('Pick'),
                closeTooltip: 'Close',
                confirm: (_) => gate.future,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await _open(tester);
      await tester.tap(find.text('Two'));
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Pick'), findsOneWidget);

      gate.complete(false);
      await tester.pumpAndSettle();
      expect(find.text('Pick'), findsOneWidget);

      await tester.tap(byIconButton('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Pick'), findsNothing);
      expect(await result, isNull);
    });
  });
}
