import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/ui/sleep_timer/sleep_timer_return_focus.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

/// A row (real [KNavRow]) that opens a modal through [SleepEntryFocus], and a
/// fallback button beside it.
class _Rig {
  final entry = SleepEntryFocus();
  final fallback = FocusNode(debugLabel: 'fallback');
  final rowEnabled = ValueNotifier<bool>(true);
  final rowShown = ValueNotifier<bool>(true);
  SleepReturnFocus? target;
  final closed = Completer<void>();

  Widget build() => MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) {
          entry.fallback = fallback;
          return Column(
            children: [
              ListenableBuilder(
                listenable: Listenable.merge([rowEnabled, rowShown]),
                builder: (_, _) => rowShown.value
                    ? SizedBox(
                        width: 240,
                        child: KNavRow(
                          icon: KIcons.sleepTimer,
                          selectedIcon: KIcons.sleepTimer,
                          label: 'Sleep',
                          selected: false,
                          focusNode: entry.node,
                          onTap: rowEnabled.value
                              ? () => entry.open(context, (_, returnFocus) {
                                  target = returnFocus as SleepReturnFocus;
                                  return closed.future;
                                })
                              : null,
                        ),
                      )
                    : const SizedBox(),
              ),
              Focus(
                focusNode: fallback,
                child: const TextButton(onPressed: null, child: Text('fb')),
              ),
            ],
          );
        },
      ),
    ),
  );

  void dispose() {
    entry.dispose();
    fallback.dispose();
    rowEnabled.dispose();
    rowShown.dispose();
  }
}

Future<_Rig> _open(WidgetTester tester) async {
  final rig = _Rig();
  addTearDown(rig.dispose);
  await tester.pumpWidget(rig.build());
  await tester.tap(find.byType(KNavRow));
  await tester.pump();
  expect(rig.target, isNotNull);
  return rig;
}

void main() {
  testWidgets('an enabled row gets focus back', (tester) async {
    final rig = await _open(tester);
    expect(rig.target!.context, same(rig.entry.node.context));
    rig.target!.requestFocus();
    await tester.pump();
    expect(rig.entry.node.hasPrimaryFocus, isTrue);
    rig.closed.complete();
  });

  testWidgets('a row that went disabled, still in the tree, hands over to the '
      'fallback', (tester) async {
    final rig = await _open(tester);
    // The row rebuilds with `onTap: null` after the timer turned off.
    rig.rowEnabled.value = false;
    await tester.pump();
    expect(rig.entry.node.context, isNotNull);
    expect(rig.entry.node.parent, isNotNull);
    expect(
      rig.entry.node.canRequestFocus,
      isFalse,
      reason:
          'a disabled InkWell must refuse focus by the time it is handed back',
    );
    expect(rig.target!.context, same(rig.fallback.context));
    rig.target!.requestFocus();
    await tester.pump();
    expect(rig.fallback.hasPrimaryFocus, isTrue);
    rig.closed.complete();
  });

  testWidgets('a row that left the tree hands over to the fallback', (
    tester,
  ) async {
    final rig = await _open(tester);
    rig.rowShown.value = false;
    await tester.pump();
    expect(rig.target!.context, same(rig.fallback.context));
    rig.target!.requestFocus();
    await tester.pump();
    expect(rig.fallback.hasPrimaryFocus, isTrue);
    rig.closed.complete();
  });

  testWidgets('no target at all: no context, no focus, no error', (
    tester,
  ) async {
    final rig = await _open(tester);
    rig.rowShown.value = false;
    rig.fallback.canRequestFocus = false;
    await tester.pump();
    expect(rig.target!.context, isNull);
    rig.target!.requestFocus();
    await tester.pump();
    expect(tester.takeException(), isNull);
    rig.closed.complete();
  });
}
