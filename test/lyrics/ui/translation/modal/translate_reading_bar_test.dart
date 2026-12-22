import 'dart:io';

import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_status.dart';
import 'package:hilody/src/lyrics/state/translation/translation_view.dart';
import 'package:hilody/src/lyrics/ui/translation/modal/translate_retranslate.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'translate_reading_host.dart';

const _title = 'Settings differ from the transliteration shown';
const _again = 'Transliterate again';
const _model = 'The saved one used Gemini · Model 1, now chosen Model 0';

TranslationView _view(String settings) => TranslationView(
  status: const TranslationStatus.ready(),
  installId: 'gemini',
  settingsDiffer: true,
  settingsJson: settings,
);

final _otherModel = _view('{"model":"m1","pluginVersion":1}');

void main() {
  // The bar is laid out with the real font: the test one is far wider.
  setUpAll(() async {
    final loader = FontLoader('Nunito');
    for (final f in ['Regular', 'Medium', 'Bold']) {
      final bytes = File('assets/fonts/Nunito-$f.ttf').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  });

  late ReadingRig rig;
  setUp(() async => rig = await ReadingRig.create());
  tearDown(() => rig.db.close());

  Future<TranslateHost> open(
    WidgetTester tester,
    TranslationView view, {
    Size size = const Size(400, 800),
    double textScale = 1,
    Locale locale = const Locale('en'),
    TranslationView? translation,
    String? tuneLoadingFor,
  }) async {
    final h = rig.host(tune: tuneOf())..tuneLoadingFor = tuneLoadingFor;
    await rig.useAi(h, gemini);
    h.container.read(rig.view.notifier).set(view);
    if (translation != null) {
      await h.turnOn();
      h.setView(translation);
    }
    await h.open(tester, size: size, textScale: textScale, locale: locale);
    await h.settle(tester);
    return h;
  }

  testWidgets('another model: the bar names both and runs again, with '
      'translation off', (tester) async {
    final h = await open(tester, _otherModel);
    expect(find.text(_title), findsOneWidget);
    expect(find.text(_model), findsOneWidget);
    await rig.tap(tester, h, find.widgetWithText(KModalButton, _again));
    expect(rig.calls, ['rerun']);
    await tester.pump(retranslateStartWait);
    await rig.unmount(tester);
  });

  testWidgets('only the plugin version differs', (tester) async {
    await open(tester, _view('{"model":"m0","pluginVersion":0}'));
    expect(find.text('plugin updated'), findsOneWidget);
    await rig.unmount(tester);
  });

  testWidgets('another style or note shows no bar', (tester) async {
    await open(
      tester,
      _view(
        '{"model":"m0","pluginVersion":1,"style":"x","instructionHash":"y"}',
      ),
    );
    expect(find.text(_title), findsNothing);
    await rig.unmount(tester);
  });

  testWidgets('with both, only the translation bar shows', (tester) async {
    await open(
      tester,
      _otherModel,
      translation: const TranslationView(
        status: TranslationStatus.other('gemini'),
        installId: 'gemini',
      ),
    );
    expect(find.text('Translate again with Google Translate'), findsOneWidget);
    expect(find.text(_model), findsNothing);
    expect(find.widgetWithText(KModalButton, _again), findsNothing);
    await rig.unmount(tester);
  });

  testWidgets('a translation bar waiting for its settings shows no other', (
    tester,
  ) async {
    // Only the translation service's settings: the reading's bar has its own.
    await open(
      tester,
      _otherModel,
      translation: const TranslationView(
        status: TranslationStatus.ready(),
        installId: 'google',
        settingsDiffer: true,
      ),
      tuneLoadingFor: 'google',
    );
    expect(find.byType(KModalButton), findsNothing);
    await rig.unmount(tester);
  });

  testWidgets('no bar while the reading runs', (tester) async {
    await open(
      tester,
      const TranslationView(
        status: TranslationStatus.loading(0, 1, background: true),
        installId: 'gemini',
        settingsDiffer: true,
        settingsJson: '{"model":"m1","pluginVersion":1}',
      ),
    );
    expect(find.text(_title), findsNothing);
    await rig.unmount(tester);
  });

  for (final (size, shell) in [
    (const Size(320, 640), 'mobile'),
    (const Size(1280, 800), 'desktop'),
  ]) {
    testWidgets('fits at 200% text in Vietnamese, $shell', (tester) async {
      await open(
        tester,
        _otherModel,
        size: size,
        textScale: 2,
        locale: const Locale('vi'),
      );
      expect(find.text('Phiên âm lại'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await rig.unmount(tester);
    });
  }

  for (final (bar, translation) in [
    ('transliteration', null),
    (
      'translation',
      const TranslationView(
        status: TranslationStatus.other('gemini'),
        installId: 'gemini',
      ),
    ),
  ]) {
    for (final width in [320.0, 393.0, 1280.0]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        for (final code in ['en', 'vi']) {
          testWidgets('the $bar button ends at the edge: $width, $scale, '
              '$code', (tester) async {
            await open(
              tester,
              _otherModel,
              size: Size(width, 800),
              textScale: scale,
              locale: Locale(code),
              translation: translation,
            );
            final button = find.byType(KModalButton);
            final ground = find
                .ancestor(of: button, matching: find.byType(ColoredBox))
                .first;
            expect(
              tester.getRect(button).right,
              moreOrLessEquals(tester.getRect(ground).right - KSpace.x4),
            );
            expect(tester.takeException(), isNull);
            await rig.unmount(tester);
          });
        }
      }
    }
  }
}
