import 'dart:ui' show SemanticsAction;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/k_modal_surface.dart';
import 'package:hilody_ui/src/widgets/k_sheet_grip.dart';
import 'package:material_ui/material_ui.dart';

import 'support/finders.dart';
import 'support/host.dart' show useWindow;
import 'support/scaled_host.dart';

/// Shared modal body exposing:
/// - a close button wired to `KBusyModalScope.of(context)` (disabled when busy),
/// - a raw close button calling `maybePop` without checking busy (still blocked
///   by `PopScope`),
/// - internal state counter verifying toggling busy never remounts the body.
class _ModalBody extends StatefulWidget {
  const _ModalBody({required this.label, this.includeList = false});

  final String label;
  final bool includeList;

  @override
  State<_ModalBody> createState() => _ModalBodyState();
}

class _ModalBodyState extends State<_ModalBody> {
  int _count = 0;

  @override
  Widget build(BuildContext context) {
    final busy = KBusyModalScope.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(child: Text(widget.label)),
              TextButton(
                onPressed: () => setState(() => _count++),
                child: Text('count $_count'),
              ),
              KIconButton(
                icon: KIcons.close,
                tooltip: 'Close',
                onPressed: busy ? null : () => Navigator.of(context).maybePop(),
              ),
              KIconButton(
                icon: KIcons.close,
                tooltip: 'Raw close',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ],
          ),
        ),
        if (widget.includeList)
          SizedBox(
            height: 200,
            child: ListView.builder(
              itemCount: 30,
              itemBuilder: (_, i) =>
                  SizedBox(height: 44, child: Text('row $i')),
            ),
          )
        else
          const SizedBox(height: 160),
      ],
    );
  }
}

Future<void> _assertBusyBlocksAll(
  WidgetTester tester, {
  required String label,
  required Offset scrimTap,
}) async {
  // Close button reading KBusyModalScope.of(context) is disabled.
  expect(tester.widget<KIconButton>(byIconButton('Close')).onPressed, isNull);
  await tester.tap(byIconButton('Close'));
  await tester.pumpAndSettle();
  expect(find.text(label), findsOneWidget);

  // Even a close button calling maybePop directly is blocked.
  await tester.tap(byIconButton('Raw close'));
  await tester.pumpAndSettle();
  expect(find.text(label), findsOneWidget);

  // System Back is blocked.
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  expect(find.text(label), findsOneWidget);

  // Scrim tap is blocked.
  await tester.tapAt(scrimTap);
  await tester.pumpAndSettle();
  expect(find.text(label), findsOneWidget);

  // Esc is blocked.
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
  expect(find.text(label), findsOneWidget);
}

void main() {
  group('bottom sheet busy lock', () {
    testWidgets(
      'busy=true blocks drag and fling on body and grip, Back, scrim, Esc, '
      'close and grip semantics; busy=false restores drag and Back',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          useWindow(tester, const Size(400, 800));
          final busy = ValueNotifier(true);
          addTearDown(busy.dispose);

          await tester.pumpWidget(
            scaledHost(
              Builder(
                builder: (context) => TextButton(
                  onPressed: () => showKSheet<void>(
                    context,
                    busy: busy,
                    builder: (_) => const _ModalBody(label: 'busy sheet'),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          );
          await tester.tap(find.text('open'));
          await tester.pumpAndSettle();
          expect(find.text('busy sheet'), findsOneWidget);

          // Grip semantics dismiss action is disabled while busy.
          final gripNode = tester.getSemantics(find.byType(KSheetGrip));
          expect(
            gripNode.getSemanticsData().hasAction(SemanticsAction.tap),
            isFalse,
          );

          // Real drag and fling on body stay open.
          await tester.drag(find.text('busy sheet'), const Offset(0, 400));
          await tester.pumpAndSettle();
          expect(find.text('busy sheet'), findsOneWidget);
          await tester.fling(
            find.text('busy sheet'),
            const Offset(0, 500),
            2000,
          );
          await tester.pumpAndSettle();
          expect(find.text('busy sheet'), findsOneWidget);

          // Real drag and fling on the grip stay open.
          final gripCenter = tester.getCenter(find.byType(KSheetGrip));
          await tester.dragFrom(gripCenter, const Offset(0, 400));
          await tester.pumpAndSettle();
          expect(find.text('busy sheet'), findsOneWidget);
          await tester.flingFrom(gripCenter, const Offset(0, 500), 2000);
          await tester.pumpAndSettle();
          expect(find.text('busy sheet'), findsOneWidget);

          await _assertBusyBlocksAll(
            tester,
            label: 'busy sheet',
            scrimTap: const Offset(200, 20),
          );

          // Flip busy off: grip semantics and drag dismiss work again.
          busy.value = false;
          await tester.pumpAndSettle();
          expect(
            tester.widget<KIconButton>(byIconButton('Close')).onPressed,
            isNotNull,
          );
          final idleGrip = tester.getSemantics(find.byType(KSheetGrip));
          expect(
            idleGrip.getSemanticsData().hasAction(SemanticsAction.tap),
            isTrue,
          );

          await tester.drag(find.text('busy sheet'), const Offset(0, 400));
          await tester.pumpAndSettle();
          expect(find.text('busy sheet'), findsNothing);

          // Reopen with busy=false and verify Back closes.
          await tester.tap(find.text('open'));
          await tester.pumpAndSettle();
          expect(find.text('busy sheet'), findsOneWidget);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(find.text('busy sheet'), findsNothing);
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'kShowBottomSheet preserves state across busy flips and keeps list scrollable',
      (tester) async {
        useWindow(tester, const Size(400, 800));
        final busy = ValueNotifier(false);
        addTearDown(busy.dispose);

        await tester.pumpWidget(
          scaledHost(
            Builder(
              builder: (context) => TextButton(
                onPressed: () => kShowBottomSheet<void>(
                  context,
                  maxHeightFraction: 0.75,
                  busy: busy,
                  builder: (_) =>
                      const _ModalBody(label: 'list sheet', includeList: true),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('count 0'));
        await tester.pump();
        expect(find.text('count 1'), findsOneWidget);

        busy.value = true;
        await tester.pump();
        expect(
          find.text('count 1'),
          findsOneWidget,
          reason: 'toggling busy must not remount the sheet body',
        );

        // Inner list still scrolls up while busy.
        final beforeTop = tester.getTopLeft(find.text('row 0')).dy;
        await tester.drag(find.text('row 1'), const Offset(0, -150));
        await tester.pumpAndSettle();
        expect(find.text('list sheet'), findsOneWidget);
        expect(
          find.text('row 0').evaluate().isEmpty ||
              tester.getTopLeft(find.text('row 0')).dy < beforeTop,
          isTrue,
        );

        // Dragging down on grip still does not dismiss.
        await tester.flingFrom(
          tester.getCenter(find.byType(KSheetGrip)),
          const Offset(0, 500),
          2000,
        );
        await tester.pumpAndSettle();
        expect(find.text('list sheet'), findsOneWidget);

        busy.value = false;
        await tester.pump();
        expect(find.text('count 1'), findsOneWidget);

        // Close via Esc once idle.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('list sheet'), findsNothing);
      },
    );
  });

  group('dialog busy lock', () {
    testWidgets(
      'showKDialog busy=true blocks Back, scrim, Esc and close; busy=false closes',
      (tester) async {
        useWindow(tester, const Size(1300, 800));
        final busy = ValueNotifier(true);
        addTearDown(busy.dispose);

        await tester.pumpWidget(
          scaledHost(
            Builder(
              builder: (context) => TextButton(
                onPressed: () => showKDialog<void>(
                  context,
                  busy: busy,
                  builder: (_) =>
                      const Dialog(child: _ModalBody(label: 'busy dialog')),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(find.text('busy dialog'), findsOneWidget);

        await _assertBusyBlocksAll(
          tester,
          label: 'busy dialog',
          scrimTap: const Offset(10, 10),
        );

        busy.value = false;
        await tester.pump();
        expect(
          tester.widget<KIconButton>(byIconButton('Close')).onPressed,
          isNotNull,
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('busy dialog'), findsNothing);
      },
    );

    testWidgets(
      'kShowDialogCard busy=true blocks Back, scrim, Esc and close; busy=false closes',
      (tester) async {
        useWindow(tester, const Size(1300, 800));
        final busy = ValueNotifier(true);
        addTearDown(busy.dispose);

        await tester.pumpWidget(
          scaledHost(
            Builder(
              builder: (context) => TextButton(
                onPressed: () => kShowDialogCard<void>(
                  context,
                  maxWidth: KLayout.dialog,
                  busy: busy,
                  builder: (_) => const _ModalBody(label: 'busy card'),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(find.text('busy card'), findsOneWidget);

        await _assertBusyBlocksAll(
          tester,
          label: 'busy card',
          scrimTap: const Offset(10, 10),
        );

        busy.value = false;
        await tester.pump();
        await tester.tap(byIconButton('Close'));
        await tester.pumpAndSettle();
        expect(find.text('busy card'), findsNothing);
      },
    );
  });

  group('side sheet busy lock', () {
    testWidgets(
      'showKSideSheet busy=true blocks Back, scrim, Esc and close; busy=false closes',
      (tester) async {
        useWindow(tester, const Size(1300, 800));
        final busy = ValueNotifier(true);
        addTearDown(busy.dispose);

        await tester.pumpWidget(
          scaledHost(
            Builder(
              builder: (context) => TextButton(
                onPressed: () => showKSideSheet<void>(
                  context,
                  busy: busy,
                  builder: (_) => const _ModalBody(label: 'busy side'),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(find.text('busy side'), findsOneWidget);

        await _assertBusyBlocksAll(
          tester,
          label: 'busy side',
          scrimTap: const Offset(50, 400),
        );

        busy.value = false;
        await tester.pump();
        expect(
          tester.widget<KIconButton>(byIconButton('Close')).onPressed,
          isNotNull,
        );
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('busy side'), findsNothing);
      },
    );
  });
}
