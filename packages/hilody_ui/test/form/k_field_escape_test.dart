import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

void main() {
  late TextEditingController controller;
  setUp(() => controller = TextEditingController(text: 'viet'));
  tearDown(() => controller.dispose());

  var escaped = 0;

  /// Escape presses (down or held) that got past the field.
  var above = 0;

  Future<void> pump(WidgetTester tester, {bool Function()? canEscape}) async {
    escaped = 0;
    above = 0;
    await tester.pumpWidget(
      host(
        Focus(
          onKeyEvent: (_, event) {
            if (event.logicalKey == LogicalKeyboardKey.escape &&
                event is! KeyUpEvent) {
              above++;
            }
            return KeyEventResult.ignored;
          },
          child: KFieldEscape(
            controller: controller,
            onEscape: () => escaped++,
            canEscape: canEscape,
            child: TextField(controller: controller, autofocus: true),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a held Esc acts once', (tester) async {
    await pump(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    expect(escaped, 1);
    expect(above, 0);
  });

  testWidgets('Esc while composing is left to the input method', (
    tester,
  ) async {
    await pump(tester);
    controller.value = controller.value.copyWith(
      composing: const TextRange(start: 0, end: 4),
    );
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.escape), isFalse);
    expect(escaped, 0);
    expect(above, 0);
    expect(controller.text, 'viet');
  });

  testWidgets('a press claimed elsewhere does nothing here', (tester) async {
    bool claim(KeyEvent event) {
      if (event is KeyDownEvent) KEscClaim.take(event);
      return false;
    }

    HardwareKeyboard.instance.addHandler(claim);
    addTearDown(() => HardwareKeyboard.instance.removeHandler(claim));
    await pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(escaped, 0);
    expect(above, 0);
  });

  testWidgets('an inactive field lets Esc through', (tester) async {
    await pump(tester, canEscape: () => false);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    expect(escaped, 0);
    expect(above, 2);
  });
}
