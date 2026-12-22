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
