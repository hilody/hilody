import 'package:flex_color_picker/flex_color_picker.dart' show ColorPicker;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/setup/k_color_picker_tile.dart';
import 'package:hilody_ui/src/widgets/setup/k_hex_color_field.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';
import '../support/scaled_host.dart';

const _labels = KColorPickerLabels(
  suggestions: 'Gợi ý',
  app: 'Màu app',
  cover: 'Bìa',
  wallpaper: 'Hình nền',
  wheel: 'Vòng sắc độ và ô đậm / sáng',
  code: 'Mã màu',
  codeIncomplete: 'Mã chưa đủ 6 ký tự: màu chưa đổi.',
  cancel: 'Huỷ',
  choose: 'Chọn',
);

const _app = Color(0xFF6750A4);
const _red = Color(0xFFE53935);
const _green = Color(0xFF43A047);

/// What the dialog returned: [done] says it closed, [result] what it gave.
class _Outcome {
  bool done = false;
  KColorChoice? result;
}

Future<_Outcome> _open(
  WidgetTester tester, {
  Color initial = const Color(0xFF1E88E5),
  Color? appColor = _app,
  bool followsApp = false,
  List<Color> suggestions = const [_red, _green],
  Color? wallpaperColor,
  Color Function(Color)? toned,
  double textScale = 1,
  Size size = const Size(412, 900),
}) async {
  useWindow(tester, size);
  final outcome = _Outcome();
  await tester.pumpWidget(
    // The scale sits above the navigator, so the dialog has it (12-06).
    scaledHost(
      Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            outcome.result = await showKColorPicker(
              context,
              title: 'Màu đầu',
              initial: initial,
              appColor: appColor,
              followsApp: followsApp,
              suggestions: suggestions,
              wallpaperColor: wallpaperColor,
              toned: toned,
              labels: _labels,
            );
            outcome.done = true;
          },
          child: const Text('open'),
        ),
      ),
      textScale: textScale,
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return outcome;
}

Finder get _code => find.byType(TextField);

String _codeText(WidgetTester tester) =>
    tester.widget<TextField>(_code).controller!.text;

Finder _tile(String label) => find.bySemanticsLabel(label);

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(_code, text);
  await tester.pump();
}

void main() {
  testWidgets('shows the title, the suggestions, the wheel and the code', (
    tester,
  ) async {
    await _open(tester);
    expect(find.text('Màu đầu'), findsOneWidget);
    expect(find.text('Gợi ý'), findsOneWidget);
    expect(find.text('Màu app'), findsOneWidget);
    expect(find.text('Bìa'), findsOneWidget);
    expect(find.byType(KColorPickerTile), findsNWidgets(3));
    // The package shows the wheel only: no picker type selector, no shades.
    expect(find.byType(SegmentedButton), findsNothing);
    expect(_codeText(tester), '1E88E5');
    expect(find.text('Huỷ'), findsOneWidget);
    expect(find.text('Chọn'), findsOneWidget);
  });

  testWidgets('Chọn returns the opened colour as a custom colour', (
    tester,
  ) async {
    final o = await _open(tester);
    await tester.tap(find.text('Chọn'));
    await tester.pumpAndSettle();
    expect(o.done, isTrue);
    expect(o.result, const KColorChoice.custom(Color(0xFF1E88E5)));
  });

  testWidgets('a typed code and Chọn return that colour', (tester) async {
    final o = await _open(tester);
    await _type(tester, '7b2cbf');
    await tester.tap(find.text('Chọn'));
    await tester.pumpAndSettle();
    expect(o.result, const KColorChoice.custom(Color(0xFF7B2CBF)));
  });

  testWidgets('a cover tile picks its colour; the tile shows it chosen', (
    tester,
  ) async {
    final o = await _open(tester);
    await tester.tap(find.byType(KColorPickerTile).at(1));
    await tester.pump();
    expect(_codeText(tester), 'E53935');
    final selected = tester
        .widgetList<KColorPickerTile>(find.byType(KColorPickerTile))
        .map((t) => t.selected)
        .toList();
    expect(selected, [false, true, false]);
    await tester.tap(find.text('Chọn'));
    await tester.pumpAndSettle();
    expect(o.result, const KColorChoice.custom(_red));
  });

  testWidgets('the Màu app tile then Chọn returns app', (tester) async {
    final o = await _open(tester);
    await tester.tap(find.byType(KColorPickerTile).first);
    await tester.pump();
    expect(_codeText(tester), '6750A4');
    await tester.tap(find.text('Chọn'));
    await tester.pumpAndSettle();
    expect(o.result, const KColorChoice.app());
  });

  testWidgets('opens on the Màu app tile when the place follows the app', (
    tester,
  ) async {
    final o = await _open(tester, initial: _app, followsApp: true);
    expect(_codeText(tester), '6750A4');
    final tiles = tester.widgetList<KColorPickerTile>(
      find.byType(KColorPickerTile),
    );
    expect(tiles.map((t) => t.selected), [true, false, false]);
    await tester.tap(find.text('Chọn'));
    await tester.pumpAndSettle();
    expect(o.result, const KColorChoice.app());
  });

  testWidgets('typing a code after the Màu app tile makes it custom', (
    tester,
  ) async {
    final o = await _open(tester, initial: _app, followsApp: true);
    await _type(tester, '6750A5');
    expect(
      tester
          .widgetList<KColorPickerTile>(find.byType(KColorPickerTile))
          .any((t) => t.selected),
      isFalse,
    );
    await tester.tap(find.text('Chọn'));
    await tester.pumpAndSettle();
    expect(o.result, const KColorChoice.custom(Color(0xFF6750A5)));
  });

  testWidgets('without an app colour there is no Màu app tile', (tester) async {
    await _open(tester, appColor: null);
    expect(find.text('Màu app'), findsNothing);
    expect(find.byType(KColorPickerTile), findsNWidgets(2));
  });

  testWidgets('without suggestions the Bìa group is gone', (tester) async {
    await _open(tester, suggestions: const []);
    expect(find.text('Bìa'), findsNothing);
    expect(find.byType(KColorPickerTile), findsOneWidget);
  });

  group('closing without choosing returns null and nothing changes', () {
    testWidgets('Huỷ', (tester) async {
      final o = await _open(tester);
      await _type(tester, '7B2CBF');
      await tester.tap(find.text('Huỷ'));
      await tester.pumpAndSettle();
      expect(o.done, isTrue);
      expect(o.result, isNull);
    });

    testWidgets('Esc', (tester) async {
      final o = await _open(tester);
      await _type(tester, '7B2CBF');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(o.done, isTrue);
      expect(o.result, isNull);
    });

    testWidgets('a tap on the scrim', (tester) async {
      final o = await _open(tester);
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(o.done, isTrue);
      expect(o.result, isNull);
    });
  });

  group('a partial code', () {
    testWidgets('shows the error line and keeps the colour', (tester) async {
      final o = await _open(tester);
      await _type(tester, '7B2');
      expect(find.text('Mã chưa đủ 6 ký tự: màu chưa đổi.'), findsOneWidget);
      // The colour is still the opened one.
      await tester.tap(find.text('Chọn'));
      await tester.pumpAndSettle();
      expect(o.result, const KColorChoice.custom(Color(0xFF1E88E5)));
    });

    testWidgets('Enter does not close the dialog', (tester) async {
      final o = await _open(tester);
      await _type(tester, '7B2');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(o.done, isFalse);
      expect(find.text('Chọn'), findsOneWidget);
    });
  });

  testWidgets('dragging the wheel changes the code and leaves Màu app', (
    tester,
  ) async {
    final o = await _open(tester, initial: _app, followsApp: true);
    final wheel = tester.getRect(find.byType(ColorPicker));
    // The hue ring: a point on its right edge, 8 dp inside the rim.
    final gesture = await tester.startGesture(
      Offset(wheel.right - 8, wheel.center.dy),
    );
    await gesture.up();
    await tester.pump();
    expect(_codeText(tester), isNot('6750A4'));
    expect(
      tester
          .widgetList<KColorPickerTile>(find.byType(KColorPickerTile))
          .any((t) => t.selected),
      isFalse,
    );
    final shown = _codeText(tester);
    await tester.tap(find.text('Chọn'));
    await tester.pumpAndSettle();
    expect(
      o.result,
      KColorChoice.custom(Color(0xFF000000 | int.parse(shown, radix: 16))),
    );
  });

  testWidgets(
    'after a wheel drag, typing a full code keeps focus; Enter chooses',
    (tester) async {
      final o = await _open(tester);
      final wheel = tester.getRect(find.byType(ColorPicker));
      final g = await tester.startGesture(
        Offset(wheel.right - 8, wheel.center.dy),
      );
      await g.up();
      await tester.pump();
      await tester.tap(_code);
      await tester.pump();
      await _type(tester, '7B2CBF');
      expect(tester.widget<TextField>(_code).focusNode!.hasFocus, isTrue);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(o.result, const KColorChoice.custom(Color(0xFF7B2CBF)));
    },
  );

  testWidgets(
    'Tab goes close, tiles, code field, Huỷ, Chọn and never stops in the wheel',
    (tester) async {
      await _open(tester, size: const Size(1400, 900));
      final seen = <String>[];
      for (var i = 0; i < 7; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final ctx = FocusManager.instance.primaryFocus!.context!;
        expect(ctx.findAncestorWidgetOfExactType<ColorPicker>(), isNull);
        if (ctx.findAncestorWidgetOfExactType<KIconButton>()?.icon ==
            KIcons.close) {
          seen.add('close');
        } else if (ctx.findAncestorWidgetOfExactType<KColorPickerTile>() !=
            null) {
          seen.add('tile');
        } else if (ctx.findAncestorWidgetOfExactType<TextField>() != null) {
          seen.add('code');
        } else if (ctx.findAncestorWidgetOfExactType<TextButton>() != null) {
          seen.add('button');
        }
      }
      expect(seen, [
        'close',
        'tile',
        'tile',
        'tile',
        'code',
        'button',
        'button',
      ]);
    },
  );

  testWidgets('with Màu app chosen the dot is the raw app colour', (
    tester,
  ) async {
    const toned = Color(0xFF010203);
    await _open(tester, initial: _app, followsApp: true, toned: (_) => toned);
    final dots = tester
        .widgetList<DecoratedBox>(
          find.descendant(
            of: find.byType(KHexColorField),
            matching: find.byType(DecoratedBox),
          ),
        )
        .map((d) => d.decoration)
        .whereType<BoxDecoration>()
        .where((d) => d.shape == BoxShape.circle)
        .map((d) => d.color);
    expect(dots, contains(_app));
    expect(dots, isNot(contains(toned)));
  });

  testWidgets('Enter in a full code is Chọn', (tester) async {
    final o = await _open(tester);
    await _type(tester, '7B2CBF');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(o.result, const KColorChoice.custom(Color(0xFF7B2CBF)));
  });

  testWidgets('the dot of the code field draws the toned colour', (
    tester,
  ) async {
    const toned = Color(0xFF010203);
    await _open(tester, toned: (_) => toned);
    final dots = tester
        .widgetList<DecoratedBox>(
          find.descendant(
            of: find.byType(KHexColorField),
            matching: find.byType(DecoratedBox),
          ),
        )
        .map((d) => d.decoration)
        .whereType<BoxDecoration>()
        .where((d) => d.shape == BoxShape.circle);
    expect(dots.map((d) => d.color), contains(toned));
  });

  testWidgets('tiles and buttons are reachable from the keyboard', (
    tester,
  ) async {
    final o = await _open(tester, size: const Size(1400, 900));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(
      FocusManager.instance.primaryFocus!.context!
          .findAncestorWidgetOfExactType<KIconButton>()
          ?.icon,
      KIcons.close,
    );
    // Tab walks the tiles and the code field (not the wheel); Enter picks a tile.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(_codeText(tester), '6750A4');
    await tester.tap(find.text('Chọn'));
    await tester.pumpAndSettle();
    expect(o.result, const KColorChoice.app());
  });

  testWidgets('semantics: tiles are buttons with a chosen state', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _open(tester, initial: _app, followsApp: true);
    expect(
      tester.getSemantics(_tile('Màu app').first),
      isSemantics(
        label: 'Màu app',
        isButton: true,
        isSelected: true,
        isFocusable: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(_tile('Bìa #E53935')),
      isSemantics(
        label: 'Bìa #E53935',
        isButton: true,
        isSelected: false,
        isFocusable: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('a small phone at 200 % text scrolls instead of overflowing', (
    tester,
  ) async {
    await _open(tester, textScale: 2, size: const Size(360, 480));
    expect(tester.takeException(), isNull);
    expect(find.text('Chọn'), findsOneWidget);
  });

  testWidgets('the wallpaper tile gives its colour as a picked one', (
    tester,
  ) async {
    const wallpaper = Color(0xFF4F7FC4);
    final outcome = await _open(tester, wallpaperColor: wallpaper);
    expect(find.text('Hình nền'), findsOneWidget);
    await tester.tap(_tile('Hình nền #4F7FC4'));
    await tester.pump();
    expect(_codeText(tester), '4F7FC4');
    await tester.tap(find.text('Chọn'));
    await tester.pumpAndSettle();
    expect(outcome.result, const KColorChoice.custom(wallpaper));
  });

  testWidgets('no suggestion at all: no heading and no gap for one', (
    tester,
  ) async {
    await _open(tester, appColor: null, suggestions: const []);
    expect(find.text('Gợi ý'), findsNothing);
    final title = tester.getBottomLeft(find.text('Màu đầu')).dy;
    expect(tester.getTopLeft(find.byType(ColorPicker)).dy, title + KSpace.x3);
  });

  testWidgets('every group of suggestions fits at 200 % text', (tester) async {
    await _open(
      tester,
      suggestions: const [_red, _green, Color(0xFF1E88E5)],
      wallpaperColor: const Color(0xFF4F7FC4),
      textScale: 2,
      size: const Size(360, 640),
    );
    expect(find.text('Hình nền'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
