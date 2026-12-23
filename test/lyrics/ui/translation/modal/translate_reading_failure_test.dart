import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_failure.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_status.dart';
import 'package:hilody/src/lyrics/state/translation/translation_view.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'translate_reading_host.dart';

const _rest = ' · lyrics use on-device transliteration';
const _retry = 'Try again';
const _setUp = 'Set up';
const _change = 'Change plugin';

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
  }) async {
    final h = rig.host();
    await rig.useAi(h, gemini);
    h.container.read(rig.view.notifier).set(view);
    await h.open(tester, size: size, textScale: textScale, locale: locale);
    await h.settle(tester);
    return h;
  }

  TranslationView failed(
    TranslationFailure failure, {
    Map<String, String> map = const {},
    int total = 0,
  }) => TranslationView(
    status: TranslationStatus.failed(failure),
    map: map,
    linesDone: map.length,
    linesTotal: total,
  );

  List<String> buttons(WidgetTester tester) => [
    for (final b in tester.widgetList<KModalButton>(find.byType(KModalButton)))
      b.label,
  ];

  final until = DateTime(2026, 1, 1, 9, 5);
  for (final (failure, title, line, actions) in [
    (
      const TranslationFailure.network(),
      'Cannot reach Gemini',
      'Network error or timeout',
      [_retry],
    ),
    (
      const TranslationFailure.server(),
      'Gemini has an error',
      "The service's server returned an error",
      [_retry],
    ),
    (
      const TranslationFailure.badKey(),
      'Gemini reports an error',
      'The API key is invalid or expired',
      [_setUp, _retry],
    ),
    (
      const TranslationFailure.needsConfig(['API key']),
      'Gemini needs to be set up',
      'Missing: API key',
      [_setUp],
    ),
    (
      TranslationFailure.rateLimited(until),
      'Gemini is paused',
      'The server reports too many requests (429) · you can try again after '
          '09:05',
      <String>[],
    ),
    (
      const TranslationFailure.quota(),
      'Gemini is out of quota',
      'This API key has no requests left · wait for the next period or change '
          'plugin',
      [_change],
    ),
    (
      const TranslationFailure.invalidResponse(),
      'The transliteration cannot be used',
      'Gemini returned a transliteration that does not match the lyrics',
      [_retry, _change],
    ),
    (
      const TranslationFailure.tooLong(),
      'The lyrics are too long to transliterate',
      'The lyrics exceed what Gemini transliterates in one run',
      [_change],
    ),
    (
      const TranslationFailure.unsupportedLanguage('ja'),
      'Gemini does not transliterate Japanese',
      'Change plugin to transliterate this language',
      [_change],
    ),
  ]) {
    testWidgets('${failure.runtimeType}: words and buttons', (tester) async {
      await open(tester, failed(failure));
      expect(find.text(title), findsOneWidget);
      expect(find.text('$line$_rest'), findsOneWidget);
      expect(buttons(tester), actions);
      // The row keeps the plugin and its ↻.
      expect(find.text('Gemini'), findsOneWidget);
      expect(find.byIcon(KIcons.refresh), findsOneWidget);
      await rig.unmount(tester);
    });
  }

  testWidgets('a removed plugin has no strip', (tester) async {
    await open(tester, failed(const TranslationFailure.pluginGone()));
    expect(find.byType(KModalButton), findsNothing);
    expect(find.textContaining(_rest), findsNothing);
    await rig.unmount(tester);
  });

  testWidgets('half done: the other lines are on device', (tester) async {
    await open(
      tester,
      failed(const TranslationFailure.network(), map: {'a': 'b'}, total: 2),
    );
    expect(
      find.text(
        'Network error or timeout · other lines use on-device transliteration',
      ),
      findsOneWidget,
    );
    await rig.unmount(tester);
  });

  testWidgets('a failed re-run over the old reading adds nothing', (
    tester,
  ) async {
    await open(
      tester,
      failed(const TranslationFailure.network(), map: {'a': 'b'}),
    );
    expect(find.text('Network error or timeout'), findsOneWidget);
    await rig.unmount(tester);
  });

  testWidgets('Try again retries', (tester) async {
    final h = await open(tester, failed(const TranslationFailure.network()));
    await rig.tap(tester, h, find.text(_retry));
    expect(rig.calls, ['retry']);
    await rig.unmount(tester);
  });

  testWidgets('Set up opens the plugin page', (tester) async {
    final h = await open(tester, failed(const TranslationFailure.badKey()));
    await rig.tap(tester, h, find.text(_setUp));
    expect(h.location, '/settings/plugins/p/gemini?section=config');
    await rig.unmount(tester);
  });

  testWidgets('Change plugin opens the source page', (tester) async {
    final h = await open(tester, failed(const TranslationFailure.quota()));
    await rig.tap(tester, h, find.text(_change));
    expect(find.text('Transliteration source'), findsOneWidget);
    expect(rig.calls, isEmpty);
    await rig.unmount(tester);
  });

  for (final (size, shell) in [
    (const Size(320, 640), 'mobile'),
    (const Size(1280, 800), 'desktop'),
  ]) {
    testWidgets('fits at 200% text in Vietnamese, $shell', (tester) async {
      final h = await open(
        tester,
        failed(const TranslationFailure.invalidResponse()),
        size: size,
        textScale: 2,
        locale: const Locale('vi'),
      );
      expect(tester.takeException(), isNull);
      await rig.tap(tester, h, find.text('Đổi plugin'));
      expect(find.text('Thêm plugin AI'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await rig.unmount(tester);
    });
  }
}
