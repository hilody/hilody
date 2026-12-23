import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/foundation/domain/stored_data.dart';
import 'package:hilody/src/lyrics/domain/reading/reading_prefs.dart';
import 'package:hilody/src/lyrics/state/reading/ai_reading_providers.dart';
import 'package:hilody/src/lyrics/state/reading/lyrics_reading_provider.dart';
import 'package:hilody/src/lyrics/state/reading/reading_settings.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/plugins/state/store_ops.dart'
    show pluginIconProvider;
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/text/state/text_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../../text/data/fake_dict_catalog.dart';
import '../../database/support/test_db.dart';
import '../../support/test_app_paths.dart';
import 'support/settings_host.dart';

const _plugin = ReadingPlugin(
  installId: 'gemini',
  name: 'Gemini',
  installedAt: 7,
  version: 1,
);

class _NoData implements StoredData {
  @override
  String get id => 'reading';
  @override
  Future<int> sizeBytes() async => 0;
  @override
  Future<void> clear() async {}
}

const _row = 'AI transliteration plugin';

void main() {
  Future<SettingsHarness> open(
    WidgetTester tester, {
    AsyncValue<List<ReadingPlugin>> plugins = const AsyncData([_plugin]),
    ReadingSourceMode source = ReadingSourceMode.aiPlugin,
    Size size = const Size(400, 1600),
    double textScale = 1,
    Locale locale = const Locale('en'),
  }) async {
    final db = openTestDb();
    addTearDown(db.close);
    final dir = Directory.systemTemp.createTempSync('reading_row');
    addTearDown(() => dir.deleteSync(recursive: true));
    final h = await pumpSettings(
      tester,
      size: size,
      textScale: textScale,
      locale: locale,
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appPathsProvider.overrideWithValue(TestAppPaths.single(dir)),
        readingPluginsProvider.overrideWithValue(plugins),
        readingCacheProvider.overrideWithValue(_NoData()),
        pluginIconProvider.overrideWith((ref, id) async => null),
        dictCatalogProvider.overrideWithValue(const FakeDictCatalog({})),
      ],
    );
    await h.container.read(readingSourceProvider.notifier).set(source);
    h.router.go(SettingsPaths.reading);
    await tester.pumpAndSettle();
    return h;
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('shows only while the source is the AI plugin, which can be '
      'chosen', (tester) async {
    final h = await open(tester, source: ReadingSourceMode.auto);
    expect(find.text(_row), findsNothing);
    await tap(tester, find.text('Transliteration source'));
    expect(
      find.text('Lyrics are sent to an AI plugin to transliterate'),
      findsOneWidget,
    );
    await tap(tester, find.text('AI plugin'));
    expect(h.container.read(readingSourceProvider), ReadingSourceMode.aiPlugin);
    expect(find.text(_row), findsOneWidget);
    expect(find.text('Not chosen'), findsOneWidget);
  });

  testWidgets('choosing a plugin only stores the install', (tester) async {
    final h = await open(tester);
    await tap(tester, find.text(_row));
    expect(
      find.text('The lyrics are sent to this plugin to transliterate them.'),
      findsOneWidget,
    );
    await tap(tester, find.text('Gemini'));
    expect(h.container.read(readingAiPluginProvider), _plugin.choice);
    expect(h.container.read(readingJobsProvider), isEmpty);
    expect(find.text('Gemini'), findsOneWidget);
    expect(find.text('Not chosen'), findsNothing);
  });

  testWidgets('a choice of an older install reads as not chosen', (
    tester,
  ) async {
    final h = await open(tester);
    await h.container.read(readingAiPluginProvider.notifier).set((
      installId: 'gemini',
      installedAt: 6,
    ));
    await tester.pumpAndSettle();
    expect(find.text('Not chosen'), findsOneWidget);
  });

  testWidgets('with no plugin the picker still opens and leads to the store', (
    tester,
  ) async {
    final h = await open(tester, plugins: const AsyncData([]));
    await tap(tester, find.text(_row));
    await tap(tester, find.text('Add an AI plugin'));
    expect(
      h.router.routerDelegate.currentConfiguration.last.matchedLocation,
      '/settings/plugins',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a list still loading shows no value and does not open', (
    tester,
  ) async {
    await open(tester, plugins: const AsyncLoading());
    expect(find.text('Not chosen'), findsNothing);
    await tap(tester, find.text(_row));
    expect(find.text('Add an AI plugin'), findsNothing);
  });

  for (final (size, shell) in [
    (const Size(320, 1600), 'mobile'),
    (const Size(1280, 900), 'desktop'),
  ]) {
    testWidgets('fits at 200% text in Vietnamese, $shell', (tester) async {
      await open(tester, size: size, textScale: 2, locale: const Locale('vi'));
      await tap(tester, find.text('Plugin AI phiên âm'));
      expect(find.text('Thêm plugin AI'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
