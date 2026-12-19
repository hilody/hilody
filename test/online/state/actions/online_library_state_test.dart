import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/library/data/membership/membership_repository.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/state/actions/online_library_state.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_play.dart'
    show cloudLibraryLocatorsProvider;
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';

import '../../../database/support/test_db.dart';
import '../../../plugins/data/store_test_support.dart';
import '../../tracks/tracks_test_support.dart';

void main() {
  late AppDatabase db;
  late PluginRows rows;
  late OnlineTrackWriter writer;
  late ProviderContainer container;
  final one = testInstallId();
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
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        pluginRowsProvider.overrideWithValue(rows),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test('shares onlineLibraryLocatorsProvider with cloud_play', () {
    expect(
      identical(cloudLibraryLocatorsProvider, onlineLibraryLocatorsProvider),
      isTrue,
    );
  });

  test('missing plugin returns false', () async {
    expect(await onlineCardInLibrary(container, one, track('a')), isFalse);
  });

  test(
    'non-streaming plugin returns false even with an in-library source row',
    () async {
      final lyricsId = testInstallId(9);
      final (_, lyricsRow) = await rows.installOrRevive(
        lyricsId,
        draftOf(packageOf()),
        const PluginSource.file('lyrics.zip'),
      );
      final sourceId = await db
          .into(db.sources)
          .insert(
            SourcesCompanion.insert(
              uid: pluginSourceUid(lyricsRow, lyricsId),
              kind: SourceKind.plugin,
              name: 'Lyrics',
              addedAt: 1000,
              updatedAt: 1000,
            ),
          );
      await db
          .into(db.tracks)
          .insert(
            TracksCompanion.insert(
              uid: 'lyrics-planted-a',
              sourceId: sourceId,
              locator: 'a',
              relPath: 'a',
              title: 'Shape of You',
              status: const Value(TrackStatus.remote),
              inLibrary: const Value(1),
              addedAt: 1000,
              updatedAt: 1000,
            ),
          );
      expect(
        await onlineCardInLibrary(container, lyricsId, track('a')),
        isFalse,
      );
    },
  );

  test('streaming plugin with no source row returns false', () async {
    await installStreaming(rows, installId: one);
    expect(await onlineCardInLibrary(container, one, track('a')), isFalse);
  });

  test(
    'tracks in library return true; non-library and removed return false',
    () async {
      await installStreaming(rows, installId: one);

      final ids = await writer.upsertCards(one, [track('a'), track('b')]);
      expect(await onlineCardInLibrary(container, one, track('a')), isFalse);

      await writer.addToLibrary(one, [track('a')]);
      expect(await onlineCardInLibrary(container, one, track('a')), isTrue);
      expect(await onlineCardInLibrary(container, one, track('b')), isFalse);

      await MembershipRepository(db).removeRemote([ids.first], 2000);
      expect(await onlineCardInLibrary(container, one, track('a')), isFalse);
    },
  );

  test('another install with the same card id does not match', () async {
    await installStreaming(rows, installId: one);
    await installStreaming(
      rows,
      installId: two,
      source: const PluginSource.file('other.zip'),
    );

    await writer.addToLibrary(two, [track('same')]);
    expect(await onlineCardInLibrary(container, one, track('same')), isFalse);
    expect(await onlineCardInLibrary(container, two, track('same')), isTrue);
  });

  test(
    'waits while installedPluginProvider is loading instead of returning false',
    () async {
      final pluginRow = await installStreaming(rows, installId: one);
      await writer.addToLibrary(one, [track('a')]);

      final plugins = StreamController<List<PluginRow>>.broadcast();
      addTearDown(plugins.close);
      final loadingContainer = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          installedPluginsProvider.overrideWith((ref) => plugins.stream),
        ],
      );
      addTearDown(loadingContainer.dispose);

      var settled = false;
      final pending = onlineCardInLibrary(loadingContainer, one, track('a'))
        ..whenComplete(() => settled = true);
      await pumpEventQueue(times: 5);
      expect(settled, isFalse);

      plugins.add([pluginRow]);
      expect(await pending, isTrue);
    },
  );

  test('rethrows when installedPluginProvider errors', () async {
    final errContainer = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        installedPluginProvider(one).overrideWithValue(
          AsyncError<PluginRow?>(StateError('plugin db'), StackTrace.empty),
        ),
      ],
    );
    addTearDown(errContainer.dispose);

    await expectLater(
      onlineCardInLibrary(errContainer, one, track('a')),
      throwsA(isA<StateError>()),
    );
  });
}
