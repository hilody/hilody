import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show FontFeature, Locale, Size, Tristate;

import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/ui/sound/now_playing_sound_bar.dart';
import 'package:kanaru/src/playback/ui/sound/sound_speed_field.dart';
import 'package:kanaru/src/playback/ui/sound/sound_speed_section.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/ui_host.dart';
import 'sound_test_host.dart';

/// Widths of the speed texts in the bundled Nunito (the default test font has
/// square glyphs and proves nothing): the number keeps its width while the
/// slider moves, the five quick picks share one row of a phone, and the text
/// on the bar fits its slot unscaled.
void main() {
  setUpAll(() async {
    final loader = FontLoader('Nunito');
    for (final f in ['Regular', 'Medium', 'Bold']) {
      final bytes = File('assets/fonts/Nunito-$f.ttf').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  });

  double natural(Text text, BuildContext context, {double scale = 1}) {
    final painter = TextPainter(
      text: TextSpan(text: text.data, style: text.style),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.linear(scale),
    )..layout();
    return painter.width;
  }

  Future<void> pumpSection(
    WidgetTester tester, {
    double speed = 1,
    Size size = const Size(412, 900),
    double textScale = 1,
    Locale? locale = const Locale('vi'),
  }) => pumpPlain(
    tester,
    SoundSpeedSection(value: speed, onChanged: (_) {}),
    size: size,
    textScale: textScale,
    locale: locale,
  );

  Finder fieldText(String text) => find.descendant(
    of: find.byType(SoundSpeedField),
    matching: find.text(text),
  );

  group('the shown value', () {
    for (final scale in [1.0, 2.0]) {
      testWidgets('keeps its width at 0,50 1,00 1,25 2,00 (text ×$scale)', (
        tester,
      ) async {
        final widths = <String, double>{};
        for (final (speed, text) in [
          (0.5, '0,50×'),
          (1.0, '1,00×'),
          (1.25, '1,25×'),
          (2.0, '2,00×'),
        ]) {
          await pumpSection(tester, speed: speed, textScale: scale);
          final shown = tester.widget<Text>(fieldText(text));
          widths[text] = natural(
            shown,
            tester.element(fieldText(text)),
            scale: scale,
          );
          expect(
            tester.getSize(fieldText(text)).width,
            lessThanOrEqualTo(48 * scale + 0.01),
            reason: '$text fits the field',
          );
        }
        final first = widths.values.first;
        for (final e in widths.entries) {
          expect(e.value, closeTo(first, 0.01), reason: e.key);
        }
      });

      testWidgets('typing "1.25" fits with the cursor and keeps the box '
          '(text ×$scale)', (tester) async {
        // English: the text field needs the Material strings that the Vietnamese
        // override of the host drops.
        await pumpSection(tester, speed: 1.25, textScale: scale, locale: null);
        final box = find.descendant(
          of: find.byType(SoundSpeedField),
          matching: find.byType(DecoratedBox),
        );
        final before = tester.getSize(box.first);
        await tester.tap(fieldText('1.25×'));
        await tester.pump();
        expect(tester.getSize(box.first), before);
        final typed = tester.widget<EditableText>(find.byType(EditableText));
        expect(typed.controller.text, '1.25');
        final painter = TextPainter(
          text: TextSpan(text: '1.25', style: typed.style),
          textDirection: TextDirection.ltr,
          textScaler: TextScaler.linear(scale),
        )..layout();
        // The cursor is 2 dp wide.
        expect(painter.width + 2, lessThanOrEqualTo(48 * scale));
        await tester.enterText(find.byType(TextField), '1.2345');
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText))
              .controller
              .text,
          '1.23',
        );
      });
    }
  });

  group('the quick picks', () {
    for (final width in [412.0, 393.0, 360.0]) {
      testWidgets('$width wide, 100 % text', (tester) async {
        await pumpSection(tester, size: Size(width, 900));
        final chips = find.byType(KChip);
        expect(chips, findsNWidgets(5));
        final rects = [for (var i = 0; i < 5; i++) tester.getRect(chips.at(i))];
        final row = rects.last.right - rects.first.left;
        // ignore: avoid_print
        print(
          'chips at $width: ${rects.map((r) => r.width.toStringAsFixed(2))} '
          'row ${row.toStringAsFixed(2)}',
        );
        final rows = rects.map((r) => r.top.round()).toSet();
        if (width >= 393) {
          expect(rows, hasLength(1), reason: 'one row at $width');
        }
      });
    }

    testWidgets('no times sign on the chip, one announced node each', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpSection(tester, speed: 1.25);
      for (final t in ['0,75', '1,00', '1,25', '1,50', '2,00']) {
        expect(find.widgetWithText(KChip, t), findsOneWidget);
      }
      final node = tester.getSemantics(find.widgetWithText(KChip, '1,25'));
      expect(node.label, '1,25×');
      expect(node.flagsCollection.isSelected, Tristate.isTrue);
      expect(find.bySemanticsLabel('1,25×'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('the digits are tabular', (tester) async {
      await pumpSection(tester);
      final text = tester.widget<Text>(
        find.descendant(
          of: find.widgetWithText(KChip, '1,25'),
          matching: find.text('1,25'),
        ),
      );
      expect(
        text.style?.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
    });
  });

  group('the bar text', () {
    testWidgets('1,50× is as wide as 1,25× and fits the 36 dp slot', (
      tester,
    ) async {
      final host = await pumpWithPlayer(
        tester,
        const Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 24 - NowPlayingSoundBar.overhang,
          ),
          child: NowPlayingSoundBar(),
        ),
        size: const Size(412, 900),
      );
      final widths = <double>[];
      for (final (speed, text) in [(1.25, '1.25×'), (1.5, '1.50×')]) {
        await host.run(tester, () => host.h.c.setSpeed(speed));
        final shown = tester.widget<Text>(find.text(text));
        final w = natural(shown, tester.element(find.text(text)));
        widths.add(w);
        // Drawn unscaled: the box on screen is as wide as the text itself.
        expect(tester.getSize(find.text(text)).width, closeTo(w, 0.5));
      }
      // ignore: avoid_print
      print('bar text: ${widths.map((w) => w.toStringAsFixed(2))} in 36 dp');
      expect(widths[1], closeTo(widths[0], 0.01));
      expect(widths[1], lessThanOrEqualTo(36));
    });

    testWidgets('200 % text: the speed icon, the strip keeps its width', (
      tester,
    ) async {
      final host = await pumpWithPlayer(
        tester,
        const NowPlayingSoundBar(),
        size: const Size(412, 900),
        textScale: 2,
      );
      final strip = tester.getSize(find.byType(KSlider)).width;
      await host.run(tester, () => host.h.c.setSpeed(1.5));
      expect(find.byIcon(KIcons.speed), findsOneWidget);
      expect(find.text('1.50×'), findsNothing);
      expect(tester.getSize(find.byType(KSlider)).width, strip);
    });
  });
}
