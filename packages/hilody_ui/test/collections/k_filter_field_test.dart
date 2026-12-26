import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

void main() {
  late TextEditingController controller;
  setUp(() => controller = TextEditingController());
  tearDown(() => controller.dispose());

  Widget field({
    ValueChanged<String>? onChanged,
    VoidCallback? onClose,
    bool autofocus = true,
  }) => Align(
    alignment: Alignment.topCenter,
    child: KFilterField(
      controller: controller,
      hint: 'Filter songs',
      closeTooltip: 'Close filter',
      onChanged: onChanged,
      autofocus: autofocus,
      onClose: onClose ?? () {},
    ),
  );

  for (final (name, brightness, scale) in hostVariants) {
    testWidgets('renders hint and icons ($name)', (tester) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(field(), brightness: brightness, textScale: scale),
      );
      expect(find.text('Filter songs'), findsOneWidget);
      expect(find.byIcon(KIcons.filter), findsOneWidget);
      expect(find.byIcon(KIcons.close), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('is 48 tall and focused on open', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(field()));
    await tester.pump();
    expect(tester.getSize(find.byType(KFilterField)).height, 48);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );
  });

  /// Shows [field] while a button beside it holds focus, as the toggle that
  /// opened it does; true when the field took it.
  Future<bool> takesFocus(WidgetTester tester, {bool autofocus = true}) async {
    useWindow(tester, const Size(400, 800));
    final button = FocusNode();
    addTearDown(button.dispose);
    Widget page({required bool open}) => host(
      Column(
        children: [
          TextButton(
            focusNode: button,
            onPressed: () {},
            child: const Text('Toggle'),
          ),
          if (open) Expanded(child: field(autofocus: autofocus)),
        ],
      ),
    );
    await tester.pumpWidget(page(open: false));
    button.requestFocus();
    await tester.pump();
    expect(button.hasFocus, isTrue);
    await tester.pumpWidget(page(open: true));
    await tester.pump();
    return tester
        .widget<EditableText>(find.byType(EditableText))
        .focusNode
        .hasFocus;
  }

  testWidgets('takes focus from the button that opened it', (tester) async {
    expect(await takesFocus(tester), isTrue);
  });

  testWidgets('leaves focus alone with autofocus off', (tester) async {
    expect(await takesFocus(tester, autofocus: false), isFalse);
  });

  testWidgets('leaves focus alone when it comes back with its text', (
    tester,
  ) async {
    controller.text = 'abc';
    expect(await takesFocus(tester), isFalse);
  });

  testWidgets('grows with the text so the whole line shows (200 %)', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    controller.text = 'Đường gợn';
    await tester.pumpWidget(host(field(), textScale: 2));
    await tester.pump();
    final box = tester.getRect(find.byType(KFilterField));
    final line = tester.getRect(find.byType(EditableText));
    expect(line.height, closeTo(48, 1));
    expect(box.top, lessThanOrEqualTo(line.top));
    expect(box.bottom, greaterThanOrEqualTo(line.bottom));
    expect(box.height, KFilterField.heightFor(const TextScaler.linear(2)));
  });

  testWidgets('Enter reports the text as submitted', (tester) async {
    useWindow(tester, const Size(400, 800));
    final submitted = <String>[];
    await tester.pumpWidget(
      host(
        Align(
          alignment: Alignment.topCenter,
          child: KFilterField(
            controller: controller,
            hint: 'Search',
            onClose: () {},
            onSubmitted: submitted.add,
            persistent: true,
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'vu');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    expect(submitted, ['vu']);
  });

  testWidgets('typing reports the text', (tester) async {
    useWindow(tester, const Size(400, 800));
    final seen = <String>[];
    await tester.pumpWidget(host(field(onChanged: seen.add)));
    await tester.enterText(find.byType(TextField), 'vu');
    expect(seen, ['vu']);
  });

  testWidgets('the cross clears the text and closes', (tester) async {
    useWindow(tester, const Size(400, 800));
    var closed = 0;
    await tester.pumpWidget(host(field(onClose: () => closed++)));
    await tester.enterText(find.byType(TextField), 'vu');
    await tester.tap(find.byIcon(KIcons.close));
    expect(controller.text, '');
    expect(closed, 1);
  });

  testWidgets('Esc clears the text and closes', (tester) async {
    useWindow(tester, const Size(1300, 800));
    var closed = 0;
    await tester.pumpWidget(host(field(onClose: () => closed++)));
    await tester.enterText(find.byType(TextField), 'vu');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(controller.text, '');
    expect(closed, 1);
  });

  testWidgets('Esc while composing is left to the input method', (
    tester,
  ) async {
    useWindow(tester, const Size(1300, 800));
    var closed = 0;
    await tester.pumpWidget(host(field(onClose: () => closed++)));
    await tester.enterText(find.byType(TextField), 'viet');
    controller.value = controller.value.copyWith(
      composing: const TextRange(start: 0, end: 4),
    );
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.escape), isFalse);
    expect(controller.text, 'viet');
    expect(closed, 0);
  });

  testWidgets('autofocus: false leaves the keyboard alone', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(field(autofocus: false)));
    await tester.pump();
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isFalse,
    );
  });

  testWidgets('the cross reports the empty text before it closes', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final log = <String>[];
    await tester.pumpWidget(
      host(
        field(
          onChanged: (v) => log.add('changed:"$v"'),
          onClose: () => log.add('closed'),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'vu');
    log.clear();
    await tester.tap(find.byIcon(KIcons.close));
    expect(log, ['changed:""', 'closed']);
  });

  testWidgets('Esc reports the empty text too', (tester) async {
    useWindow(tester, const Size(1300, 800));
    final seen = <String>[];
    await tester.pumpWidget(host(field(onChanged: seen.add)));
    await tester.enterText(find.byType(TextField), 'vu');
    seen.clear();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(seen, ['']);
  });

  group('persistent', () {
    final clearButton = find.byWidgetPredicate(
      (w) => w is Tooltip && w.message == 'Xoá',
    );
    Widget persistent(VoidCallback onClose) => Align(
      alignment: Alignment.topCenter,
      child: KFilterField(
        controller: controller,
        hint: 'Tìm plugin',
        closeTooltip: 'Xoá',
        autofocus: false,
        persistent: true,
        onClose: onClose,
      ),
    );

    testWidgets('clear shows only with text and never closes', (tester) async {
      useWindow(tester, const Size(400, 800));
      var closed = 0;
      await tester.pumpWidget(host(persistent(() => closed++)));
      expect(clearButton, findsNothing);
      await tester.enterText(find.byType(TextField), 'ab');
      await tester.pump();
      expect(clearButton, findsOneWidget);
      await tester.tap(clearButton);
      await tester.pump();
      expect(controller.text, isEmpty);
      expect(clearButton, findsNothing);
      expect(closed, 0);
    });

    testWidgets('Esc clears the text without closing', (tester) async {
      useWindow(tester, const Size(400, 800));
      var closed = 0;
      await tester.pumpWidget(host(persistent(() => closed++)));
      await tester.enterText(find.byType(TextField), 'ab');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(controller.text, isEmpty);
      expect(closed, 0);
    });

    testWidgets('does not take the keyboard unless asked', (tester) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(
          Align(
            alignment: Alignment.topCenter,
            child: KFilterField(
              controller: controller,
              hint: 'Tìm plugin',
              persistent: true,
              onClose: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isFalse,
      );
    });

    testWidgets('Esc on an empty field reaches the parent', (tester) async {
      useWindow(tester, const Size(400, 800));
      var reached = 0;
      await tester.pumpWidget(
        host(
          CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () => reached++,
            },
            child: persistent(() {}),
          ),
        ),
      );
      await tester.tap(find.byType(TextField));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(reached, 1);
      // With text, Esc clears and stays inside the field.
      await tester.enterText(find.byType(TextField), 'ab');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(controller.text, isEmpty);
      expect(reached, 1);
    });

    testWidgets('is a filled pill on surfaceContainerHighest', (tester) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(host(persistent(() {})));
      final decoration = tester
          .widget<TextField>(find.byType(TextField))
          .decoration!;
      final scheme = Theme.of(tester.element(find.byType(TextField)))
          .colorScheme;
      expect(decoration.filled, isTrue);
      expect(decoration.fillColor, scheme.surfaceContainerHighest);
    });

    testWidgets('disabled field ignores text entry and hides clear button', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      controller.text = 'ed sheeran';
      final changes = <String>[];
      await tester.pumpWidget(
        host(
          Align(
            alignment: Alignment.topCenter,
            child: KFilterField(
              controller: controller,
              hint: 'Search on Navidrome',
              closeTooltip: 'Clear',
              persistent: true,
              enabled: false,
              onClose: () {},
              onChanged: changes.add,
            ),
          ),
        ),
      );
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
      expect(find.byIcon(KIcons.close), findsNothing);
      await tester.enterText(find.byType(TextField), 'adele');
      expect(changes, isEmpty);
      expect(controller.text, 'ed sheeran');
    });

    testWidgets('disabled field ignores Esc even if previously focused', (
      tester,
    ) async {
      useWindow(tester, const Size(1300, 800));
      final enabled = ValueNotifier<bool>(true);
      addTearDown(enabled.dispose);
      final changes = <String>[];
      await tester.pumpWidget(
        host(
          ValueListenableBuilder<bool>(
            valueListenable: enabled,
            builder: (_, isEnabled, _) => Align(
              alignment: Alignment.topCenter,
              child: KFilterField(
                controller: controller,
                hint: 'Search on Navidrome',
                closeTooltip: 'Clear',
                persistent: true,
                enabled: isEnabled,
                onClose: () {},
                onChanged: changes.add,
              ),
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'ed sheeran');
      changes.clear();
      enabled.value = false;
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(changes, isEmpty);
      expect(controller.text, 'ed sheeran');
    });
  });

  group('tap outside', () {
    var taps = 0;

    Widget page() => Column(
      children: [
        KFilterField(
          controller: controller,
          hint: 'Filter songs',
          closeTooltip: 'Close filter',
          onClose: () {},
        ),
        TextButton(onPressed: () => taps++, child: const Text('Outside')),
      ],
    );

    bool focused(WidgetTester tester) => tester
        .widget<EditableText>(find.byType(EditableText))
        .focusNode
        .hasFocus;

    setUp(() => taps = 0);
    // The override must be back to null before the test ends (the binding
    // checks it before any tearDown runs).
    Future<void> on(TargetPlatform p, Future<void> Function() body) async {
      debugDefaultTargetPlatformOverride = p;
      try {
        await body();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }

    testWidgets('a touch tap on Android unfocuses, keeps text, acts once', (
      tester,
    ) async {
      await on(TargetPlatform.android, () async {
        useWindow(tester, const Size(400, 800));
        await tester.pumpWidget(host(page()));
        await tester.pump();
        await tester.enterText(find.byType(TextField), 'jazz');
        expect(focused(tester), isTrue);
        await tester.tap(find.text('Outside'));
        await tester.pump();
        expect(focused(tester), isFalse);
        expect(controller.text, 'jazz');
        expect(taps, 1);
      });
    });

    testWidgets('a touch drag on Android keeps the focus', (tester) async {
      await on(TargetPlatform.android, () async {
        useWindow(tester, const Size(400, 800));
        await tester.pumpWidget(host(page()));
        await tester.pump();
        expect(focused(tester), isTrue);
        await tester.drag(find.text('Outside'), const Offset(0, 120));
        await tester.pump();
        expect(focused(tester), isTrue);
        expect(taps, 0);
      });
    });

    testWidgets('a mouse click on Linux uses the framework default', (
      tester,
    ) async {
      await on(TargetPlatform.linux, () async {
        useWindow(tester, const Size(400, 800));
        await tester.pumpWidget(host(page()));
        await tester.pump();
        expect(focused(tester), isTrue);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(
          location: tester.getCenter(find.text('Outside')),
        );
        await mouse.down(tester.getCenter(find.text('Outside')));
        await tester.pump();
        expect(focused(tester), isFalse);
        await mouse.up();
        await mouse.removePointer();
        expect(taps, 1);
      });
    });
  });
}
