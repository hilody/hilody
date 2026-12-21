import 'package:drift/drift.dart' show Value, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/state/plugin_run_info_provider.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../data/store_test_support.dart';
import 'state_test_support.dart';

void main() {
  late StateHarness h;
  final id = testInstallId();

  setUp(() async {
    h = StateHarness();
    await h.container
        .read(pluginRowsProvider)
        .installOrRevive(
          id,
          draftOf(packageOf()),
          const PluginSource.repo('https://repo.example.com/plugins.json', 'x'),
        );
  });
  tearDown(() => h.dispose());

  Future<void> addLyrics(
    String key,
    String provider, {
    String? synced,
    String? plain,
    String? romanized,
    String? romanizedLanguage,
    String? rubyJson,
    bool found = true,
  }) => h.db
      .into(h.db.onlineLyrics)
      .insert(
        found
            ? OnlineLyricsCompanion.insert(
                cacheKey: key,
                providerId: provider,
                status: OnlineLyricsStatus.found,
                remoteId: const Value('r'),
                syncedText: Value(synced),
                plainText: Value(plain),
                romanizedText: Value(romanized),
                romanizedLanguage: Value(romanizedLanguage),
                rubyJson: Value(rubyJson),
                fetchedAt: 1,
              )
            : OnlineLyricsCompanion.insert(
                cacheKey: key,
                providerId: provider,
                status: OnlineLyricsStatus.notFound,
                fetchedAt: 1,
              ),
      );

  Future<void> setStorage(String json) => h.db.customUpdate(
    'UPDATE plugin_data SET storage_json = ?1 WHERE install_id = ?2',
    variables: [Variable<String>(json), Variable<String>(id)],
  );

  group('own storage', () {
    test('is 0 bytes when nothing is stored', () async {
      expect(await h.container.read(pluginStorageBytesProvider(id).future), 0);
    });

    test('measures the stored keys and values', () async {
      await setStorage('{"token":"abcdef"}');
      expect(
        await h.container.read(pluginStorageBytesProvider(id).future),
        'token'.length + 'abcdef'.length,
      );
    });

    test('clearing empties it and bumps the clear counter', () async {
      await setStorage('{"token":"abcdef"}');
      final before = await h.container
          .read(pluginStorageStoreProvider)
          .read(id);
      await h.container.read(pluginDataOpsProvider).clearStorage(id);
      final after = await h.container.read(pluginStorageStoreProvider).read(id);
      expect(after.json, isEmpty);
      expect(after.rev, before.rev + 1);
      expect(await h.container.read(pluginStorageBytesProvider(id).future), 0);
    });
  });

  group('saved lyrics', () {
    test('none for a plugin that saved nothing', () async {
      final stats = await h.container.read(savedLyricsStatsProvider(id).future);
      expect(stats.count, 0);
      expect(stats.bytes, 0);
    });

    test(
      'counts only found rows of that plugin, with their text size',
      () async {
        await addLyrics('a', id, synced: 'abcd', plain: 'xy');
        await addLyrics('b', id, plain: 'é'); // two bytes in UTF-8
        await addLyrics('c', id, found: false);
        await addLyrics('a', 'other', plain: 'zzzz');
        final stats = await h.container.read(
          savedLyricsStatsProvider(id).future,
        );
        expect(stats.count, 2);
        expect(stats.bytes, 4 + 2 + 2);
        expect(stats.misses, 1, reason: 'the saved "no lyrics" answer');
        expect(stats.hasAny, isTrue);
      },
    );

    test(
      'counts romanized and ruby UTF-8 bytes in saved lyrics stats',
      () async {
        await addLyrics(
          'r',
          id,
          plain: 'ab', // 2 bytes
          romanized: 'éé', // 4 bytes UTF-8
          romanizedLanguage: 'ja-Latn', // 7 bytes
          rubyJson: '{"a":{"ruby":[]}}', // 17 bytes
        );
        final stats = await h.container.read(
          savedLyricsStatsProvider(id).future,
        );
        expect(stats.count, 1);
        expect(stats.bytes, 2 + 4 + 7 + 17);
      },
    );

    test(
      'only misses: no songs, no bytes, Clear still has an effect',
      () async {
        await addLyrics('a', id, found: false);
        await addLyrics('b', id, found: false);
        await addLyrics('c', 'other', found: false);
        final stats = await h.container.read(
          savedLyricsStatsProvider(id).future,
        );
        expect((stats.count, stats.bytes, stats.misses), (0, 0, 2));
        expect(stats.hasAny, isTrue);
        await h.container.read(pluginDataOpsProvider).clearSavedLyrics(id);
        final after = await h.container.read(
          savedLyricsStatsProvider(id).future,
        );
        expect(after.hasAny, isFalse);
        expect(await h.db.select(h.db.onlineLyrics).get(), hasLength(1));
      },
    );

    test('clearing deletes that plugin\'s rows only, never pins', () async {
      await addLyrics('a', id, plain: 'one');
      await addLyrics('a', 'other', plain: 'two');
      await h.container.read(pluginDataOpsProvider).clearSavedLyrics(id);
      final left = await h.db.select(h.db.onlineLyrics).get();
      expect(left.map((r) => r.providerId), ['other']);
      expect(
        (await h.container.read(savedLyricsStatsProvider(id).future)).count,
        0,
      );
      expect(await h.db.select(h.db.lyricsPins).get(), isEmpty);
    });
  });
}
