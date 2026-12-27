import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/download_progress.dart';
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
  Future<bool> download(ReadingLang lang) async {
    actions.add('download ${lang.name}');
    return false;
  }

  @override
  Future<void> cancel(ReadingLang lang) async {
    actions.add('cancel ${lang.name}');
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
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is KIconButton && w.tooltip == 'Clear saved transliterations',
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'Plugin transliterations only return when you search for lyrics again.',
      ),
      findsOneWidget,
    );
  });

  Finder button(String tooltip) =>
      find.byWidgetPredicate((w) => w is KIconButton && w.tooltip == tooltip);
  final downloadJa = button('Download Japanese dictionary');

  testWidgets('cancelled dictionary returns to the missing state', (
    tester,
  ) async {
    await _open(tester, ja: const DictError(DictErrorKind.cancelled));
    final missing = find.text('only kana can be transliterated');
    expect(tester.widget<Text>(missing).style?.color, isNull);
    expect(downloadJa, findsOneWidget);
  });

  testWidgets(
    'Lyrics opens transliteration, disabling hides every dependent section and updates the summary',
    (tester) async {
      final h = await _open(tester, location: SettingsPaths.lyrics);
      expect(find.text('On · Automatic'), findsOneWidget);
      await tester.tap(find.text('Japanese, Chinese and Korean lyrics'));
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
      expect(find.text('Japanese, Chinese and Korean lyrics'), findsOneWidget);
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
          expect(
            find.text('Lyrics are sent to an AI plugin to transliterate'),
            findsOneWidget,
          );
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
      expect(find.textContaining('1 KB ·'), findsOneWidget);
      await tester.tap(find.text('Transliteration source'));
      await tester.pumpAndSettle();
      expect(
        find.text('Lyrics are sent to an AI plugin to transliterate'),
        findsOneWidget,
      );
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
        find.text('10.0 MB · only kana can be transliterated'),
        findsOneWidget,
      );
      expect(find.text('Downloaded · 8.0 MB'), findsOneWidget);
      await tester.tap(downloadJa);
      await tester.tap(button('Clear Chinese dictionary'));
      expect(catalog.actions, ['download ja', 'remove zh']);
    },
  );

  testWidgets('a running download shows its amount and can be cancelled', (
    tester,
  ) async {
    final catalog = _Catalog();
    await _open(
      tester,
      catalog: catalog,
      ja: const DictDownloading(
        DownloadProgress.downloading(4613735, 10905190),
      ),
    );
    expect(find.text('Downloading 42 % · 4.4 / 10.4 MB'), findsOneWidget);
    await tester.tap(button('Cancel download of Japanese dictionary'));
    expect(catalog.actions, ['cancel ja']);
  });

  testWidgets('an installing dictionary cannot be cancelled', (tester) async {
    final catalog = _Catalog();
    await pumpSettings(
      tester,
      location: SettingsPaths.reading,
      size: const Size(400, 2800),
      reduceMotion: true,
      overrides: [
        readingCacheProvider.overrideWithValue(_Cache()),
        dictCatalogProvider.overrideWithValue(catalog),
        dictStatusProvider.overrideWith(
          (ref, lang) => Stream.value(
            lang == ReadingLang.ja
                ? const DictDownloading(DownloadProgress.installing())
                : const DictNotDownloaded(),
          ),
        ),
      ],
    );
    expect(find.text('Installing…'), findsOneWidget);
    expect(find.byIcon(KIcons.close), findsNothing);
    await tester.tap(
      button('Installing Japanese dictionary'),
      warnIfMissed: false,
    );
    expect(catalog.actions, isEmpty);
  });

  testWidgets('a failed download can be tried again', (tester) async {
    final catalog = _Catalog();
    await _open(
      tester,
      catalog: catalog,
      zh: const DictError(DictErrorKind.network),
    );
    final failed = find.text(
      'Download failed. Check your network and try again.',
    );
    expect(
      tester.widget<Text>(failed).style?.color,
      Theme.of(tester.element(failed)).colorScheme.error,
    );
    expect(tester.getSemantics(failed), isSemantics(isLiveRegion: true));
    expect(
      find.descendant(
        of: button('Try again: Chinese dictionary'),
        matching: find.byIcon(KIcons.refresh),
      ),
      findsOneWidget,
    );
    await tester.tap(button('Try again: Chinese dictionary'));
    expect(catalog.actions, ['download zh']);
  });
}
