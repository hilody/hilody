import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/lyrics/ui/reading/reading_names.dart';
import 'package:hilody/src/lyrics/ui/translation/modal/translate_switch_row.dart';
import 'package:hilody/src/text/domain/romanizer.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The row of "Dịch lời" in the bundled Nunito, on a 390 dp phone.
void main() {
  setUpAll(() async {
    final loader = FontLoader('Nunito');
    for (final f in ['Regular', 'Medium', 'Bold']) {
      final bytes = File('assets/fonts/Nunito-$f.ttf').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  });

  Future<void> pump(
    WidgetTester tester,
    String choice, {
    double width = 390,
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: app!,
        ),
        home: Scaffold(
          body: Column(
            children: [
              TranslateSwitchRow(
                label: 'Japanese',
                value: true,
                switchLabel: 'switch',
                onChanged: (_) {},
                choice: choice,
                choiceLabel: choice,
                onChoose: () {},
              ),
            ],
          ),
        ),
      ),
    );
  }

  for (final locale in ['en', 'vi']) {
    final l = lookupAppLocalizations(Locale(locale));
    for (final lang in ReadingLang.values) {
      for (final style in readingStyles(lang)) {
        if (offReadingStyles.contains(style)) continue;
        final name = readingStyleButtonName(l, style);
        testWidgets('shows all of "$name" ($locale)', (tester) async {
          await pump(tester, name);
          expect(
            tester
                .renderObject<RenderParagraph>(find.text(name))
                .didExceedMaxLines,
            isFalse,
          );
        });
      }
    }
  }

  testWidgets('is 52 dp tall with a one line choice on desktop', (
    tester,
  ) async {
    await pump(tester, 'Romaji');
    expect(tester.getSize(find.byType(TranslateSwitchRow)).height, 52);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('grows without overflow at 200% on a 320 dp phone', (
    tester,
  ) async {
    await pump(tester, 'Furigana + Romaji', width: 320, textScale: 2);
    expect(tester.takeException(), isNull);
    final row = tester.getRect(find.byType(TranslateSwitchRow));
    final text = tester.getRect(find.text('Furigana + Romaji'));
    expect(row.height, greaterThan(52));
    expect(row.top <= text.top && text.bottom <= row.bottom, isTrue);
  });
}
