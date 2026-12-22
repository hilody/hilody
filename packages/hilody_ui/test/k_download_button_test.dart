import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/k_icon_button_face.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

Widget _idle() => KDownloadButton(
  icon: KIcons.download,
  tooltip: 'Download x',
  onPressed: () {},
);

Widget _running({double? value, VoidCallback? onCancel}) =>
    KDownloadButton.running(
      value: value,
      tooltip: 'Cancel x',
      onCancel: onCancel,
    );

FocusNode _focusNode(WidgetTester tester) =>
    Focus.of(tester.element(find.byType(KIconButtonFace)));

void main() {
  testWidgets('both forms are the same square on each shell', (tester) async {
    for (final (window, side) in [
      (const Size(400, 800), 48.0),
      (const Size(1400, 900), 40.0),
    ]) {
      useWindow(tester, window);
      for (final button in [
        _idle(),
        _running(value: 0.5, onCancel: () {}),
        _running(),
      ]) {
        await tester.pumpWidget(
          host(Center(child: button), textScale: 2, reduceMotion: true),
        );
        expect(
          tester.getSize(find.byType(KDownloadButton)),
          Size.square(side),
          reason: '$window',
        );
      }
    }
  });

  testWidgets('a tap or Space on a running download cancels it once', (
    tester,
  ) async {
    var cancels = 0;
    await tester.pumpWidget(
      host(Center(child: _running(value: 0.5, onCancel: () => cancels++))),
    );
    expect(find.byIcon(KIcons.close), findsOneWidget);
    await tester.tap(find.byType(KDownloadButton));
    expect(cancels, 1);
    _focusNode(tester).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(cancels, 2);
  });

  testWidgets('without onCancel: no cross, disabled, no tap action', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(host(Center(child: _running())));
    expect(find.byIcon(KIcons.close), findsNothing);
    expect(
      tester.getSemantics(find.byType(KDownloadButton)),
      matchesSemantics(
        label: 'Cancel x',
        isButton: true,
        hasEnabledState: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('focus stays through cancel, installing and delete', (
    tester,
  ) async {
    Future<void> show(Widget button) =>
        tester.pumpWidget(host(Center(child: button), reduceMotion: true));
    await show(_running(value: 0.5, onCancel: () {}));
    final node = _focusNode(tester)..requestFocus();
    await tester.pump();
    await show(_running());
    await tester.pump();
    expect(node.hasPrimaryFocus, isTrue);
    await show(_idle());
    await tester.pump();
    expect(node.hasPrimaryFocus, isTrue);
  });

  testWidgets('a tap while installing does not reach the row', (tester) async {
    var rowTaps = 0;
    await tester.pumpWidget(
      host(
        Center(
          child: InkWell(
            onTap: () => rowTaps++,
            child: Padding(
              padding: const EdgeInsets.all(40),
              child: _running(),
            ),
          ),
        ),
      ),
    );
    await tester.tapAt(tester.getCenter(find.byType(KDownloadButton)));
    expect(rowTaps, 0);
  });

  // A state per step: what the button is, and the call it makes.
  Widget step(int i, List<String> calls) => switch (i) {
    0 => KDownloadButton(
      icon: KIcons.download,
      tooltip: 'Download x',
      onPressed: () => calls.add('download'),
    ),
    1 => _running(value: 0.5, onCancel: () => calls.add('cancel')),
    2 => _running(),
    _ => KDownloadButton(
      icon: KIcons.delete,
      tooltip: 'Delete x',
      onPressed: () => calls.add('delete'),
    ),
  };
  const actions = ['download', 'cancel', null, 'delete'];

  for (var from = 0; from < 3; from++) {
    final to = from + 1;
    testWidgets('a tap held from state $from to $to runs nothing', (
      tester,
    ) async {
      final calls = <String>[];
      Future<void> show(int i) => tester.pumpWidget(
        host(Center(child: step(i, calls)), reduceMotion: true),
      );
      await show(from);
      final held = await tester.startGesture(
        tester.getCenter(find.byType(KDownloadButton)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await show(to);
      await held.up();
      await tester.pump();
      expect(calls, isEmpty);
      await tester.tap(find.byType(KDownloadButton));
      await tester.pump();
      expect(calls, [?actions[to]]);
    });

    testWidgets('Space held from state $from to $to runs one action', (
      tester,
    ) async {
      final calls = <String>[];
      Future<void> show(int i) => tester.pumpWidget(
        host(Center(child: step(i, calls)), reduceMotion: true),
      );
      await show(from);
      _focusNode(tester).requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
      final first = [?actions[from]];
      expect(calls, first);
      await show(to);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
      expect(calls, first);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      expect(calls, [...first, ?actions[to]]);
    });
  }

  for (final (name, from, secondFirst) in [
    ('a second finger lifted before the change', 2, true),
    ('a second finger put down after the change', 1, false),
  ]) {
    testWidgets('$name does not free the held one', (tester) async {
      final calls = <String>[];
      Future<void> show(int i) => tester.pumpWidget(
        host(Center(child: step(i, calls)), reduceMotion: true),
      );
      await show(from);
      final centre = tester.getCenter(find.byType(KDownloadButton));
      final a = await tester.startGesture(centre);
      await tester.pump(const Duration(milliseconds: 50));
      if (secondFirst) {
        final b = await tester.startGesture(centre);
        await b.up();
        await tester.pump();
        await show(3);
      } else {
        await show(3);
        await tester.startGesture(centre);
      }
      await a.up();
      await tester.pump();
      expect(calls, isEmpty);
    });
  }

  testWidgets('one new tap after two fingers runs once', (tester) async {
    final calls = <String>[];
    Future<void> show(int i) => tester.pumpWidget(
      host(Center(child: step(i, calls)), reduceMotion: true),
    );
    await show(1);
    final centre = tester.getCenter(find.byType(KDownloadButton));
    final a = await tester.startGesture(centre);
    await show(3);
    final b = await tester.startGesture(centre);
    await a.up();
    await b.up();
    await tester.pump();
    expect(calls, isEmpty);
    await tester.tap(find.byType(KDownloadButton));
    await tester.pump();
    expect(calls, ['delete']);
  });

  testWidgets('Space still works after a tap that was dragged away', (
    tester,
  ) async {
    final calls = <String>[];
    await tester.pumpWidget(host(Center(child: step(0, calls))));
    final drag = await tester.startGesture(
      tester.getCenter(find.byType(KDownloadButton)),
    );
    await drag.moveBy(const Offset(200, 0));
    await drag.up();
    await tester.pumpWidget(host(Center(child: step(3, calls))));
    _focusNode(tester).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(calls, ['delete']);
  });

  testWidgets('an unknown value stands still under reduced motion', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(Center(child: _running(onCancel: () {})), reduceMotion: true),
    );
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
  });
}
