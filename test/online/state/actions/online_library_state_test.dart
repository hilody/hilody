import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart' hide SavedItems;
import 'package:hilody/src/library/data/membership/membership_repository.dart';
import 'package:hilody/src/library/data/membership/saved_item_store.dart';
import 'package:hilody/src/library/domain/membership/saved_items.dart';
import 'package:hilody/src/library/state/membership/membership_providers.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/online/data/match/play_match_store.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/state/actions/online_library_state.dart';
import 'package:hilody/src/online/state/match/match_states.dart';
import 'package:hilody/src/playback/data/track_info_rows.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_play.dart'
    show cloudLibraryLocatorsProvider;
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:logging/logging.dart';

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

  test('a view-only song is in the library as its version', () async {
    final view = await installStreaming(
      rows,
      installId: one,
      manifest: streamingWith(
        name: 'Apple Music',
        script: {'music.search': 'search.js'},
      ),
    );
    await installStreaming(
      rows,
      installId: two,
      source: const PluginSource.file('other.zip'),
      manifest: streamingWith(name: 'Other'),
    );
    final store = PlayMatchStore(
      db,
      writer,
      rows,
      loadRows: (ids) => loadTrackInfos(db, ids),
      remoteSources: () => RemoteSources.unknown,
    );
    final scope = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        pluginRowsProvider.overrideWithValue(rows),
        installedPluginProvider(one).overrideWithValue(AsyncData(view)),
        playMatchStoreProvider.overrideWithValue(store),
        libraryMembershipProvider.overrideWithValue(MembershipRepository(db)),
      ],
    );
    addTearDown(scope.dispose);
    Future<bool> inside() => onlineCardInLibrary(scope, one, track('a'));

    expect(await inside(), isFalse);
    final version = await store.saveCard(
      (installId: one, itemId: 'a'),
      two,
      track('v1'),
    );
    expect(await inside(), isFalse);
    await MembershipRepository(db).addRemote([version], 2000);
    expect(await inside(), isTrue);
  });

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

  group('saved collection helpers', () {
    test('savedItemKindOf maps albums and playlists and rejects others', () {
      expect(savedItemKindOf(OnlineCardKind.album), SavedItemKind.album);
      expect(
        savedItemKindOf(OnlineCardKind.playlist),
        SavedItemKind.playlistRemote,
      );
      expect(savedItemKindOf(OnlineCardKind.track), isNull);
      expect(savedItemKindOf(OnlineCardKind.artist), isNull);
    });

    test('savedArtistLine formats artists, subtitle, and fallback by kind', () {
      expect(
        savedArtistLine(
          OnlineCardKind.album,
          artists: const [
            CardRef(id: 'a1', name: 'The Weeknd'),
            CardRef(id: 'a2', name: 'Daft Punk'),
          ],
          subtitle: 'Ignored',
          fallback: 'Ignored Fallback',
        ),
        'The Weeknd, Daft Punk',
      );
      expect(
        savedArtistLine(
          OnlineCardKind.playlist,
          subtitle: 'Ignored Subtitle',
          fallback: '  Curator  ',
        ),
        'Curator',
      );
      expect(savedArtistLine(OnlineCardKind.playlist, subtitle: 'Ignored'), '');
      expect(
        savedArtistLine(
          OnlineCardKind.album,
          subtitle: '  Album Artist  ',
          fallback: 'Fallback',
        ),
        'Album Artist',
      );
      expect(
        savedArtistLine(
          OnlineCardKind.album,
          subtitle: '   ',
          fallback: '  Fallback Artist ',
        ),
        'Fallback Artist',
      );
      expect(savedArtistLine(OnlineCardKind.album), '');
    });

    test('onlineSavedStateOf reads saved, unsaved, tombstoned, and non-saveable kinds', () async {
      final row = await installStreaming(rows, installId: one);
      final expectedRef = (
        sourceUid: pluginSourceUid(row, one),
        kind: SavedItemKind.album,
        remoteId: 'alb-1',
      );

      // Non-saveable kinds skip lookup and return null ref.
      expect(
        await onlineSavedStateOf(
          container,
          one,
          OnlineCardKind.artist,
          'art-1',
        ),
        (ref: null, saved: false),
      );
      expect(
        await onlineSavedStateOf(container, one, OnlineCardKind.track, 't-1'),
        (ref: null, saved: false),
      );

      // Missing plugin returns null ref.
      expect(
        await onlineSavedStateOf(container, two, OnlineCardKind.album, 'alb-1'),
        (ref: null, saved: false),
      );

      // Unsaved album returns canonical ref with saved=false.
      expect(
        await onlineSavedStateOf(container, one, OnlineCardKind.album, 'alb-1'),
        (ref: expectedRef, saved: false),
      );

      // Saved album returns canonical ref with saved=true.
      await writer.saveItem(
        one,
        kind: SavedItemKind.album,
        remoteId: 'alb-1',
        snapshot: const SavedItemSnapshot(
          title: 'After Hours',
          artistLine: 'The Weeknd',
          trackCount: 1,
          capped: false,
        ),
        cards: [track('t1')],
        complete: true,
        capped: false,
      );
      expect(
        await onlineSavedStateOf(container, one, OnlineCardKind.album, 'alb-1'),
        (ref: expectedRef, saved: true),
      );

      // Un-saved (tombstoned) album reads back as saved=false.
      await SavedItemStore(db).unsave(expectedRef, 2000);
      expect(
        await onlineSavedStateOf(container, one, OnlineCardKind.album, 'alb-1'),
        (ref: expectedRef, saved: false),
      );
    });

    test('onlineSavedStateOf throws TimeoutException when savedRemoteIds or plugin load stalls', () async {
      await installStreaming(rows, installId: one);

      final hangingStore = _HangingSavedItems();
      final stallStoreContainer = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          pluginRowsProvider.overrideWithValue(rows),
          savedItemsProvider.overrideWithValue(hangingStore),
        ],
      );
      addTearDown(stallStoreContainer.dispose);

      await expectLater(
        onlineSavedStateOf(
          stallStoreContainer,
          one,
          OnlineCardKind.album,
          'alb-1',
          timeout: const Duration(milliseconds: 20),
        ),
        throwsA(isA<TimeoutException>()),
      );

      final plugins = StreamController<List<PluginRow>>.broadcast();
      addTearDown(plugins.close);
      final stallPluginContainer = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          installedPluginsProvider.overrideWith((ref) => plugins.stream),
        ],
      );
      addTearDown(stallPluginContainer.dispose);

      await expectLater(
        onlineSavedStateOf(
          stallPluginContainer,
          one,
          OnlineCardKind.album,
          'alb-1',
          timeout: const Duration(milliseconds: 20),
        ),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('readOnlineSavedStateOrUnsaved falls back to unsaved on timeout and error and logs type only', () async {
      final row = await installStreaming(rows, installId: one);
      await writer.saveItem(
        one,
        kind: SavedItemKind.playlistRemote,
        remoteId: 'pl-1',
        snapshot: const SavedItemSnapshot(
          title: 'Mix',
          artistLine: 'Curator',
          trackCount: 1,
          capped: false,
        ),
        cards: [track('t1')],
        complete: true,
        capped: false,
      );

      // Happy path returns saved=true.
      final ok = await readOnlineSavedStateOrUnsaved(
        container,
        one,
        OnlineCardKind.playlist,
        'pl-1',
        timeout: const Duration(seconds: 1),
      );
      expect(ok, (
        ref: (
          sourceUid: pluginSourceUid(row, one),
          kind: SavedItemKind.playlistRemote,
          remoteId: 'pl-1',
        ),
        saved: true,
      ));

      final records = <LogRecord>[];
      final sub = Logger('online.library_state').onRecord.listen(records.add);
      addTearDown(sub.cancel);

      // Timeout path falls back to unsaved and logs TimeoutException only.
      final timeoutContainer = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          pluginRowsProvider.overrideWithValue(rows),
          savedItemsProvider.overrideWithValue(_HangingSavedItems()),
        ],
      );
      addTearDown(timeoutContainer.dispose);

      final timedOut = await readOnlineSavedStateOrUnsaved(
        timeoutContainer,
        one,
        OnlineCardKind.playlist,
        'pl-1',
        timeout: const Duration(milliseconds: 20),
      );
      expect(timedOut, (ref: null, saved: false));
      expect(
        records.any((r) => r.message.contains('TimeoutException')),
        isTrue,
      );

      // Error path falls back to unsaved and logs exception type only (no message).
      records.clear();
      final errContainer = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          pluginRowsProvider.overrideWithValue(rows),
          savedItemsProvider.overrideWithValue(
            _FailingSavedItems(
              StateError('sensitive https://secret.example/id'),
            ),
          ),
        ],
      );
      addTearDown(errContainer.dispose);

      final failed = await readOnlineSavedStateOrUnsaved(
        errContainer,
        one,
        OnlineCardKind.playlist,
        'pl-1',
        timeout: const Duration(seconds: 1),
      );
      expect(failed, (ref: null, saved: false));
      expect(
        records.any(
          (r) =>
              r.message.contains('StateError') &&
              !r.message.contains('secret.example'),
        ),
        isTrue,
      );
    });
  });
}

class _HangingSavedItems implements SavedItems {
  @override
  Future<Set<String>> savedRemoteIds(
    String sourceUid,
    String kind,
    Iterable<String> remoteIds,
  ) => Completer<Set<String>>().future;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FailingSavedItems implements SavedItems {
  _FailingSavedItems(this.error);
  final Object error;

  @override
  Future<Set<String>> savedRemoteIds(
    String sourceUid,
    String kind,
    Iterable<String> remoteIds,
  ) async => throw error;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
