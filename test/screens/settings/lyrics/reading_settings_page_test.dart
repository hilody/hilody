import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/domain/stored_data.dart';
import 'package:hilody/src/lyrics/state/reading/lyrics_reading_provider.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';

import '../../../text/data/fake_dict_catalog.dart';

import 'package:hilody/src/text/domain/dict_status.dart';
import 'package:hilody/src/text/domain/romanizer.dart';
import 'package:hilody/src/text/state/text_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/settings_host.dart';

class _Cache implements StoredData {
  @override
  String get id => 'readings';
  @override
  Future<int> sizeBytes() async => 1024;
  @override
  Future<void> clear() async {}
}

class _Catalog extends FakeDictCatalog {
  _Catalog() : super(const {});
  final actions = <String>[];
  @override
  Future<void> download(ReadingLang lang) async {
    actions.add('download ${lang.name}');
  }

  @override
  Future<void> remove(ReadingLang lang) async {
    actions.add('remove ${lang.name}');
  }
}

Future<SettingsHarness> _open(
  WidgetTester tester, {
  double width = 400,
  double scale = 1,
  String location = SettingsPaths.reading,
  _Catalog? catalog,
  DictStatus ja = const DictNotDownloaded(estimatedSizeBytes: 10485760),
  DictStatus zh = const DictNotDownloaded(),
}) => pumpSettings(
  tester,
  location: location,
  size: Size(width, 2800),
  textScale: scale,
  overrides: [
    readingCacheProvider.overrideWithValue(_Cache()),
    dictCatalogProvider.overrideWithValue(catalog ?? _Catalog()),
    dictStatusProvider.overrideWith(
      (ref, lang) => Stream.value(lang == ReadingLang.ja ? ja : zh),
    ),
  ],
);

void main() {
  testWidgets('clear dialog explains when plugin readings return', (
    tester,
  ) async {
    await _open(tester);
    await tester.tap(find.text('Clear').last);
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'Plugin transliterations only return when you search for lyrics again.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('cancelled dictionary returns to the missing state', (
    tester,
  ) async {
    await _open(tester, ja: const DictError(DictErrorKind.cancelled));
    final missing = find.text(
      'Not downloaded · only kana can be transliterated',
    );
    expect(tester.widget<Text>(missing).style?.color, isNull);
    expect(find.text('Download'), findsNWidgets(2));
  });

  for (final progress in [
    null,
    double.nan,
    double.infinity,
    double.negativeInfinity,
  ]) {
    testWidgets('unknown progress $progress omits percentage', (tester) async {
      await _open(tester, ja: DictDownloading(progress: progress));
      expect(find.text('Downloading…'), findsOneWidget);
    });
  }

  testWidgets(
    'Lyrics opens transliteration, disabling hides every dependent section and updates the summary',
    (tester) async {
      final h = await _open(tester, location: SettingsPaths.lyrics);
      expect(find.text('On · Automatic'), findsOneWidget);
      await tester.tap(find.text('Transliteration'));
      await tester.pumpAndSettle();
      const titles = [
        'By language',
        'Display',
        'Source',
        'On-device dictionaries',
        'Data',
      ];
      for (final title in titles) {
        expect(find.text(title), findsOneWidget);
      }
      await tester.tap(find.text('Show transliteration'));
      await tester.pumpAndSettle();
      expect(h.store.read('lyrics.reading.enabled'), false);
      for (final title in titles) {
        expect(find.text(title), findsNothing);
      }
      h.router.pop();
      await tester.pumpAndSettle();
      expect(find.text('On · Automatic'), findsNothing);
      expect(find.text('Transliteration'), findsOneWidget);
    },
  );

  for (final width in [400.0, 1400.0]) {
    testWidgets('all five pickers persist choices at width $width', (
      tester,
    ) async {
      final h = await _open(tester, width: width);
      for (final (title, initial, option, key, value) in [
        (
          'Japanese',
          'Furigana and Romaji',
          'Romaji only',
          'ja_style',
          'romajiOnly',
        ),
        (
          'Chinese',
          'Pinyin below lyrics',
          'Pinyin above characters',
          'zh_style',
          'pinyinAbove',
        ),
        (
          'Korean',
          'Romaja below lyrics',
          'No transliteration',
          'ko_style',
          'off',
        ),
        ('Transliteration text size', 'Medium', 'Large', 'size', 'large'),
        (
          'Transliteration source',
          'Automatic',
          'On device only',
          'source',
          'onDeviceOnly',
        ),
      ]) {
        expect(find.text(initial), findsOneWidget);
        await tester.tap(find.text(title));
        await tester.pumpAndSettle();
        if (key.endsWith('_style')) {
          expect(find.text('Default'), findsOneWidget);
          expect(
            find.descendant(
              of: find.widgetWithText(SelectionRow, initial),
              matching: find.text('Default'),
            ),
            findsOneWidget,
          );
        }
        if (key == 'source') {
          expect(find.text('Coming soon'), findsOneWidget);
          await tester.tap(find.text('AI plugin'), warnIfMissed: false);
          await tester.pumpAndSettle();
          expect(find.text('AI plugin'), findsOneWidget);
          expect(h.store.read('lyrics.reading.source'), isNull);
        }
        await tester.tap(find.text(option));
        await tester.pumpAndSettle();
        expect(h.store.read('lyrics.reading.$key'), value);
        expect(find.text(option), findsOneWidget);
      }
    });
    testWidgets('200% text shows storage and source options at width $width', (
      tester,
    ) async {
      await _open(tester, width: width, scale: 2);
      expect(find.textContaining('1.0 KB ·'), findsOneWidget);
      await tester.tap(find.text('Transliteration source'));
      await tester.pumpAndSettle();
      expect(find.text('Coming soon'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'not downloaded and installed dictionaries dispatch the correct action',
    (tester) async {
      final catalog = _Catalog();
      await _open(
        tester,
        catalog: catalog,
        zh: const DictDownloaded(sizeBytes: 8388608),
      );
      expect(
        find.text(
          'Not downloaded · about 10.0 MB · only kana can be transliterated',
        ),
        findsOneWidget,
      );
      expect(find.text('Downloaded · 8.0 MB'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Download Japanese dictionary'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Clear Chinese dictionary'), findsOneWidget);
      await tester.tap(find.text('Download'));
      await tester.tap(find.text('Clear').first);
      expect(catalog.actions, ['download ja', 'remove zh']);
    },
  );

  testWidgets('a download shows progress and a failed download can retry', (
    tester,
  ) async {
    final catalog = _Catalog();
    await _open(
      tester,
      catalog: catalog,
      ja: const DictDownloading(progress: .42),
      zh: const DictError(DictErrorKind.network),
    );
    expect(find.text('Downloading… 42 %'), findsOneWidget);
    expect(
      find.text('Download failed. Check your network and try again.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Download'));
    expect(catalog.actions, ['download zh']);
  });
}
