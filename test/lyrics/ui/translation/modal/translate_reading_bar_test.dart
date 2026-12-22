import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_status.dart';
import 'package:hilody/src/lyrics/state/translation/translation_view.dart';
import 'package:hilody/src/lyrics/ui/translation/modal/translate_retranslate.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'translate_reading_host.dart';

const _title = 'Settings differ from the translation shown';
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
  }) async {
    final h = rig.host(tune: tuneOf());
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
}
