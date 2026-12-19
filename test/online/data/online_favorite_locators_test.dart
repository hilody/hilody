import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/row_uids.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/library/data/favorites_repository.dart';
import 'package:hilody/src/online/data/lookup/online_favorite_locators.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/state/actions/online_favorite_locators_provider.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../../database/support/test_db.dart';
import '../../plugins/data/store_test_support.dart';
import '../tracks/tracks_test_support.dart';

void main() {
  late AppDatabase db;
  late PluginRows rows;
  late OnlineTrackWriter writer;
  late FavoritesRepository favorites;
  late OnlineFavoriteLocators locators;
  final one = testInstallId();
  // A file install of its own: a second repository slug is another row.
  final two = fileId('Other');

  setUp(() {
    db = openTestDb();
    rows = PluginRows(db, clock: () => 1000);
    writer = OnlineTrackWriter(
      db,
      rows,
      configOf(db, rows),
      storageOf(db),
      now: () => 1000,
    );
    favorites = FavoritesRepository(db, now: () => 2000);
    locators = OnlineFavoriteLocators(db);
  });
  tearDown(() => db.close());

  Future<String> sourceUidOf(String installId) async {
    final row = (await rows.liveById(installId))!;
    return sourceUidForRemote(
      SourceKind.plugin,
      pluginSourceAccount(row),
      installId,
    );
  }

  Future<Set<String>> read(String installId) async =>
      locators.watch(await sourceUidOf(installId)).first;

  Future<void> favorite(String installId, String card, {bool on = true}) async {
    final ids = await writer.upsertCards(installId, [track(card)]);
    await favorites.setFavorite(ids, on);
  }

  test('a source with no row and no favourite gives an empty set', () async {
    await installStreaming(rows);
    await writer.upsertCards(one, [track('a')]);
    expect(await read(one), isEmpty);
  });

  test('a favourite appears and goes away when it is taken out', () async {
    await installStreaming(rows);
    await favorite(one, 'a');
    await favorite(one, 'b');
    expect(await read(one), {'a', 'b'});
    await favorite(one, 'a', on: false);
    expect(await read(one), {'b'});
  });

  test('a track that is not a favourite is left out', () async {
    await installStreaming(rows);
    await writer.upsertCards(one, [track('a'), track('b')]);
    await favorite(one, 'b');
    expect(await read(one), {'b'});
  });

  test('another install\'s favourites are left out', () async {
    await installStreaming(rows);
    await installStreaming(
      rows,
      installId: two,
      source: const PluginSource.file('other.zip'),
    );
    await favorite(one, 'same');
    await favorite(two, 'same');
    await favorite(two, 'only-two');
    expect(await read(one), {'same'});
    expect(await read(two), {'same', 'only-two'});
  });

  test('a removed source is left out', () async {
    await installStreaming(rows);
    await favorite(one, 'a');
    final uid = await sourceUidOf(one);
    await db.customStatement(
      'UPDATE sources SET deleted_at = 5 WHERE uid = ?',
      [uid],
    );
    expect(await locators.watch(uid).first, isEmpty);
  });

  test('the stream follows a change and does not repeat an equal set', () async {
    await installStreaming(rows);
    final uid = await sourceUidOf(one);
    final seen = <Set<String>>[];
    final sub = locators.watch(uid).listen(seen.add);
    addTearDown(sub.cancel);
    await pumpEventQueue();
    await favorite(one, 'a');
    await pumpEventQueue();
    // An unrelated write (another track's row) changes nothing the query says.
    await writer.upsertCards(one, [track('z')]);
    await pumpEventQueue();
    expect(seen, [
      <String>{},
      {'a'},
    ]);
  });

  group('onlineFavoriteLocatorsProvider', () {
    test('stays loading with no value while plugin row is loading', () async {
      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          installedPluginProvider(one)
              .overrideWithValue(const AsyncLoading<PluginRow?>()),
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(
        onlineFavoriteLocatorsProvider(one),
        (_, _) {},
      );
      addTearDown(sub.close);
      await pumpEventQueue();

      final state = sub.read();
      expect(state.hasValue, isFalse);
      expect(state.hasError, isFalse);
      expect(state.isLoading, isTrue);
    });

    test('exposes error when plugin row failed to load', () async {
      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          installedPluginProvider(one).overrideWithValue(
            AsyncError<PluginRow?>(StateError('db error'), StackTrace.empty),
          ),
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(
        onlineFavoriteLocatorsProvider(one),
        (_, _) {},
      );
      addTearDown(sub.close);
      await pumpEventQueue();

      final state = sub.read();
      expect(state.hasError, isTrue);
      expect(state.hasValue, isFalse);
    });

    test(
      'emits empty set for loaded missing or non-streaming plugin',
      () async {
        final lyricsId = testInstallId(9);
        final (_, lyricsRow) = await rows.installOrRevive(
          lyricsId,
          draftOf(packageOf()),
          const PluginSource.file('lyrics.zip'),
        );
        final container = ProviderContainer(
          retry: (_, _) => null,
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            installedPluginProvider(one)
                .overrideWithValue(const AsyncData<PluginRow?>(null)),
            installedPluginProvider(lyricsId)
                .overrideWithValue(AsyncData<PluginRow?>(lyricsRow)),
          ],
        );
        addTearDown(container.dispose);

        final missingSub = container.listen(
          onlineFavoriteLocatorsProvider(one),
          (_, _) {},
        );
        final lyricsSub = container.listen(
          onlineFavoriteLocatorsProvider(lyricsId),
          (_, _) {},
        );
        addTearDown(missingSub.close);
        addTearDown(lyricsSub.close);
        await pumpEventQueue();

        expect(missingSub.read().value, isEmpty);
        expect(lyricsSub.read().value, isEmpty);
      },
    );

    test('emits favourites once plugin row loads', () async {
      final pluginRow = await installStreaming(rows, installId: one);
      await favorite(one, 'a');

      final pluginsStream = StreamController<List<PluginRow>>();
      addTearDown(pluginsStream.close);
      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          installedPluginsProvider.overrideWith((ref) => pluginsStream.stream),
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(
        onlineFavoriteLocatorsProvider(one),
        (_, _) {},
      );
      addTearDown(sub.close);
      await pumpEventQueue();
      expect(sub.read().hasValue, isFalse);

      pluginsStream.add([pluginRow]);
      await pumpEventQueue(times: 5);
      expect(sub.read().value, {'a'});
    });
  });
}
