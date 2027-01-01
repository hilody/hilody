import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart' show cloudAccountStatesAppOverride;
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/domain/local_copies.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/data/membership/membership_repository.dart';
import 'package:hilody/src/library/domain/music_folder.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/state/membership/membership_providers.dart';
import 'package:hilody/src/library/state/menus/online_song_entry.dart';
import 'package:hilody/src/library/state/music_folders_providers.dart';
import 'package:hilody/src/library/ui/library_locations.dart';
import 'package:hilody/src/library/ui/menus/menu_loaders.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/library/ui/menus/menu_page_presenter.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/platform/domain/file_manager.dart';
import 'package:hilody/src/platform/state/file_manager_provider.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody/src/playback/state/stream_store_provider.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';
import 'package:hilody_ui/hilody_ui.dart' show KIcons;
import 'package:logging/logging.dart';

import '../../../database/support/test_db.dart';
import '../../../playback/support/fake_local_copies.dart';
import '../../../support/memory_settings_store.dart';
import '../../browse/support/library_fixture.dart';
import 'menu_fixtures.dart';

class _SpyMembership extends MembershipRepository {
  _SpyMembership(super.db);

  int inLibraryOfCalls = 0;

  @override
  Future<Set<TrackId>> inLibraryOf(Iterable<TrackId> ids) {
    inLibraryOfCalls++;
    return super.inLibraryOf(ids);
  }
}

class _StubFileManager implements FileManager {
  @override
  bool get canReveal => false;

  @override
  bool get canTrash => false;

  @override
  Future<Result<void, FileManagerError>> reveal(String path) async =>
      const Ok(null);
}

class _StubOnlineEntry implements OnlineSongEntry {
  const _StubOnlineEntry(this._links);

  final OnlineSongLinks _links;

  @override
  ProviderListenable<OnlineSongLinks> linksOf(OnlineSongKey song) =>
      Provider((_) => _links);

  @override
  Future<OnlineSongLinks> readLinks(
    ProviderContainer container,
    OnlineSongKey song,
  ) async => _links;
}

void main() {
  group('songMenuSpec membership and cloud rows', () {
    late AppDatabase db;
    late _SpyMembership spy;
    late ProviderContainer container;
    late int localSrc;
    late int pluginSrc;
    late int cloudSrc;

    const pluginLinks = OnlineSongLinks(
      artists: [
        OnlineTextPiece(
          'The Weeknd',
          place: OnlinePlace(location: '/online/a/1', name: 'The Weeknd'),
        ),
      ],
      album: OnlineAlbum(
        'After Hours',
        place: OnlinePlace(location: '/online/al/9', name: 'After Hours'),
      ),
      webLink: 'https://audius.co/weeknd/blinding-lights',
    );

    late FakeLocalCopies copies;
    final stored = <int>{};
    Stream<Set<int>>? storedRead;
    setUp(() async {
      stored.clear();
      storedRead = null;
      copies = FakeLocalCopies();
      db = openTestDb();
      addTearDown(db.close);
      spy = _SpyMembership(db);
      container = ProviderContainer(
        overrides: [
          networkOfflineProvider.overrideWithValue(true),
          cachedTrackIdsProvider.overrideWith(
            (_) => storedRead ?? Stream.value({...stored}),
          ),
          localCopiesProvider.overrideWithValue(copies),
          appDatabaseProvider.overrideWithValue(db),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          libraryMembershipProvider.overrideWithValue(spy),
          onlineSongEntryProvider.overrideWithValue(
            const _StubOnlineEntry(pluginLinks),
          ),
          remoteSourcesProvider.overrideWithValue(
            RemoteSources({
              'audius': const RemoteSourceEntry(
                name: 'Audius',
                live: true,
                account: null,
                locked: false,
              ),
            }),
          ),
        ],
      );
      addTearDown(container.dispose);
      localSrc = await addSource(db, name: 'Music');
      pluginSrc = await addSource(
        db,
        kind: SourceKind.plugin,
        name: 'Audius',
        root: 'audius',
      );
      cloudSrc = await addSource(
        db,
        kind: SourceKind.subsonic,
        uid: 'u1',
        name: 'Navidrome',
      );
    });

    for (final plugin in [true, false]) {
      test(
        'queue tiles follow ${plugin ? "offline plugin" : "gone cloud song"} and its copy',
        () async {
          final src = plugin ? pluginSrc : cloudSrc;
          final id = TrackId(
            await addLibraryTrack(
              db,
              source: src,
              locator: 'song',
              title: 'Perfect',
              status: TrackStatus.remote,
            ),
          );
          final info = TrackInfo(
            id: id,
            title: 'Perfect',
            status: TrackAvailability.remote,
            relPath: 'song',
            remote: plugin
                ? RemoteTrackInfo(
                    sourceId: src,
                    installId: 'audius',
                    locator: 'song',
                  )
                : null,
            cloudSourceUid: plugin ? null : 'u1',
            cloudSourceKind: plugin ? null : SourceKind.subsonic,
            cloudGone: !plugin,
          );
          final l = env().l10n;
          for (final kept in [false, true]) {
            if (kept) {
              copies.ready[id.value] = const LocalCopyFile(
                fileName: 'x.mp3',
                format: 'mp3',
              );
            }
            final spec = await songMenuSpec(
              container,
              env(),
              info,
              const MenuOrigin.list(),
            );
            final reason = kept
                ? null
                : plugin
                ? l.playbackNoticePausedOffline
                : l.cloudGone('Navidrome');
            expect(spec.actionBar!.playNextDisabledReason, reason);
            expect(spec.actionBar!.enqueueDisabledReason, reason);
            if (plugin) expect(spec.header.note, 'Audius');
          }
        },
      );
    }

    for (final scenario in ['whole', 'partial', 'unread']) {
      test('offline plugin song stored $scenario', () async {
        final id = TrackId(
          await addLibraryTrack(
            db,
            source: pluginSrc,
            locator: 'song',
            title: 'Perfect',
            status: TrackStatus.remote,
          ),
        );
        if (scenario == 'whole') stored.add(id.value);
        if (scenario == 'unread') {
          storedRead = Stream.error(StateError('stored'));
        }
        final spec = await songMenuSpec(
          container,
          env(),
          TrackInfo(
            id: id,
            title: 'Perfect',
            status: TrackAvailability.remote,
            relPath: 'song',
            remote: RemoteTrackInfo(
              sourceId: pluginSrc,
              installId: 'audius',
              locator: 'song',
            ),
          ),
          const MenuOrigin.list(),
        );
        final reason = scenario == 'whole'
            ? null
            : env().l10n.playbackNoticePausedOffline;
        expect(spec.actionBar!.playNextDisabledReason, reason);
        expect(spec.actionBar!.enqueueDisabledReason, reason);
      });
    }

    test('local song does not query inLibraryOf', () async {
      final id = TrackId(
        await addLibraryTrack(
          db,
          source: localSrc,
          locator: 'a.flac',
          title: 'Ocean Eyes',
          artists: ['Billie Eilish'],
          album: 'dont smile at me',
        ),
      );
      final spec = await songMenuSpec(
        container,
        env(),
        trackInfo(id: id.value, title: 'Ocean Eyes'),
        const MenuOrigin.list(),
      );
      expect(spy.inLibraryOfCalls, 0);
      expect(hasRow(spec, MenuItemId.library), isFalse);
    });

    test(
      'plugin remote song flips go-to and library row based on in_library',
      () async {
        final id = TrackId(
          await addLibraryTrack(
            db,
            source: pluginSrc,
            locator: 'p-1',
            title: 'Blinding Lights',
            artists: ['The Weeknd'],
            album: 'After Hours',
            albumArtist: 'The Weeknd',
            status: TrackStatus.remote,
          ),
        );
        final info = TrackInfo(
          id: id,
          title: 'Blinding Lights',
          status: TrackAvailability.remote,
          relPath: 'p-1',
          artist: 'The Weeknd',
          album: 'After Hours',
          remote: RemoteTrackInfo(
            sourceId: pluginSrc,
            installId: 'audius',
            locator: 'p-1',
          ),
        );

        // Not in Library yet: plugin pages + Add to library.
        final outSpec = await songMenuSpec(
          container,
          env(),
          info,
          const MenuOrigin.list(),
        );
        expect(spy.inLibraryOfCalls, 1);
        expect(rowOf(outSpec, MenuItemId.library).title, 'Add to library');
        expect(rowOf(outSpec, MenuItemId.library).icon, KIcons.addToLibrary);
        expect(
          outSpec.pages[goToPageKey]!.groups.single.first.action,
          const MenuAction.go('/online/al/9', extra: 'After Hours'),
        );

        // Add to Library: Library pages + Remove from library in Advanced.
        await spy.addRemote([id], 2000);
        final inSpec = await songMenuSpec(
          container,
          env(),
          info,
          const MenuOrigin.list(),
        );
        expect(spy.inLibraryOfCalls, 2);
        expect(
          rowOf(inSpec, MenuItemId.libraryRemove).title,
          'Remove from library',
        );
        expect(
          rowOf(inSpec, MenuItemId.libraryRemove).icon,
          KIcons.removeFromLibrary,
        );
        final inGo = inSpec.pages[goToPageKey]!.groups.single;
        expect(
          inGo[0].action,
          MenuAction.go(
            LibraryLocations.album(albumKeyOf('After Hours', 'The Weeknd')),
          ),
        );
        expect(
          inGo[1].action,
          MenuAction.go(
            LibraryLocations.artist(ArtistKey(groupKey('The Weeknd'))),
          ),
        );
      },
    );

    test('cloud remote row loads without ItemGoneException and never shows web links', () async {
      final id = TrackId(
        await addLibraryTrack(
          db,
          source: cloudSrc,
          locator: 'sub-1',
          title: 'Bellyache',
          artists: ['Billie Eilish'],
          album: 'dont smile at me',
          albumArtist: 'Billie Eilish',
          status: TrackStatus.remote,
        ),
      );
      final info = TrackInfo(
        id: id,
        title: 'Bellyache',
        status: TrackAvailability.remote,
        relPath: 'sub-1',
        artist: 'Billie Eilish',
        album: 'dont smile at me',
        cloudSourceUid: 'u1',
        cloudSourceKind: SourceKind.subsonic,
      );

      // Not in Library: no go-to, no copy link/open, Add to library.
      final outSpec = await songMenuSpec(
        container,
        env(),
        info,
        const MenuOrigin.list(),
      );
      expect(hasRow(outSpec, MenuItemId.goTo), isFalse);
      expect(hasRow(outSpec, MenuItemId.openOnSource), isFalse);
      expect(rowOf(outSpec, MenuItemId.library).title, 'Add to library');

      // In Library: Library go-to + Remove from library, still no web links.
      await spy.addRemote([id], 2000);
      final inSpec = await songMenuSpec(
        container,
        env(),
        info,
        const MenuOrigin.list(),
      );
      final inGo = inSpec.pages[goToPageKey]!.groups.single;
      expect(
        inGo[0].action,
        MenuAction.go(
          LibraryLocations.album(
            albumKeyOf('dont smile at me', 'Billie Eilish'),
          ),
        ),
      );
      expect(
        inGo[1].action,
        MenuAction.go(
          LibraryLocations.artist(ArtistKey(groupKey('Billie Eilish'))),
        ),
      );
      expect(hasRow(inSpec, MenuItemId.openOnSource), isFalse);
      expect(
        rowOf(inSpec, MenuItemId.libraryRemove).title,
        'Remove from library',
      );
    });

    test('songMenuSpec reflects cloud gone, removed account, and live sync errors on header line 3', () async {
      final goneId = TrackId(
        await addLibraryTrack(
          db,
          source: cloudSrc,
          locator: 'sub-gone',
          title: 'Moon (m4a)',
          artists: ['Fixture'],
          durationMs: 378000,
          status: TrackStatus.remote,
        ),
      );
      final goneInfo = TrackInfo(
        id: goneId,
        title: 'Moon (m4a)',
        status: TrackAvailability.remote,
        relPath: 'sub-gone',
        artist: 'Fixture',
        durationMs: 378000,
        cloudSourceUid: 'u1',
        cloudSourceKind: SourceKind.subsonic,
        cloudGone: true,
      );
      final goneSpec = await songMenuSpec(
        container,
        env(),
        goneInfo,
        const MenuOrigin.list(),
      );
      expect(goneSpec.header.note, '6:18 · No longer on Navidrome');
      expect(goneSpec.header.noteDanger, isTrue);

      // Live sync states (needsLogin, no route, unreachable) on a synced WebDAV track.
      final davSrc = await addSource(
        db,
        kind: SourceKind.webdav,
        uid: 'dav-status',
        name: 'Rclone',
      );
      final davId = TrackId(
        await addLibraryTrack(
          db,
          source: davSrc,
          locator: 'Music/moon.m4a',
          title: 'Moon (m4a)',
          artists: ['Fixture'],
          durationMs: 378000,
        ),
      );
      final davInfo = TrackInfo(
        id: davId,
        title: 'Moon (m4a)',
        status: TrackAvailability.present,
        relPath: 'Music/moon.m4a',
        artist: 'Fixture',
        durationMs: 378000,
        cloudSourceUid: 'dav-status',
        cloudSourceKind: SourceKind.webdav,
      );

      Future<MenuSpec> loadWithStatus(CloudSyncStatus syncStatus) async {
        final c = ProviderContainer(
          overrides: [
            extensionRegistryProvider.overrideWithValue(
              ExtensionRegistry()..install(const [OnlineExtension()]),
            ),
            appDatabaseProvider.overrideWithValue(db),
            favoriteTrackIdsProvider.overrideWith(
              (ref) => Stream.value(const <TrackId>{}),
            ),
            musicFoldersProvider.overrideWith(
              (ref) => Stream.value(const <MusicFolder>[]),
            ),
            libraryMembershipProvider.overrideWithValue(spy),
            fileManagerProvider.overrideWithValue(_StubFileManager()),
            settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
            remoteSourcesProvider.overrideWithValue(RemoteSources({})),
            cloudAccountStatesAppOverride,
            cloudStatusProvider.overrideWith(
              (ref, uid) => Stream.value(syncStatus),
            ),
          ],
        );
        try {
          return await songMenuSpec(c, env(), davInfo, const MenuOrigin.list());
        } finally {
          c.dispose();
        }
      }

      final okSpec = await loadWithStatus(
        const CloudSyncStatus(SyncPhase.idle),
      );
      expect(okSpec.header.note, '6:18 · Rclone');
      expect(okSpec.header.noteDanger, isFalse);

      final unreachableSpec = await loadWithStatus(
        const CloudSyncStatus(
          SyncPhase.failed,
          error: SourceError(SourceErrorKind.unreachable),
        ),
      );
      expect(unreachableSpec.header.note, '6:18 · Can’t connect · Rclone');
      expect(unreachableSpec.header.noteDanger, isFalse);

      // The device has a network here: only the server has no route.
      final offlineSpec = await loadWithStatus(
        const CloudSyncStatus(
          SyncPhase.failed,
          error: SourceError(SourceErrorKind.offline),
        ),
      );
      expect(offlineSpec.header.note, '6:18 · Can’t connect · Rclone');
      expect(offlineSpec.header.noteDanger, isFalse);

      final loginSpec = await loadWithStatus(
        const CloudSyncStatus(SyncPhase.needsLogin),
      );
      expect(loginSpec.header.note, '6:18 · Sign in again · Rclone');
      expect(loginSpec.header.noteDanger, isTrue);
      expect(
        loginSpec.actionBar!.playNextDisabledReason,
        'Sign in again · Rclone',
      );
      expect(
        loginSpec.actionBar!.enqueueDisabledReason,
        'Sign in again · Rclone',
      );
      expect(unreachableSpec.actionBar!.playNextDisabledReason, isNull);

      // Soft-deleted cloud account -> Account deleted (muted).
      await (db.update(db.sources)..where((s) => s.id.equals(davSrc))).write(
        const SourcesCompanion(deletedAt: Value(1000)),
      );
      final removedSpec = await songMenuSpec(
        container,
        env(),
        davInfo,
        const MenuOrigin.list(),
      );
      expect(removedSpec.header.note, '6:18 · Account deleted · Rclone');
      expect(removedSpec.header.noteDanger, isFalse);
    });

    test(
      'selectionMenuSpec counts only remote tracks that are in the library',
      () async {
        final localId = TrackId(
          await addLibraryTrack(
            db,
            source: localSrc,
            locator: 'l-1.flac',
            title: 'Ocean Eyes',
          ),
        );
        final remoteOutId = TrackId(
          await addLibraryTrack(
            db,
            source: pluginSrc,
            locator: 'r-out',
            title: 'Not In Lib',
            status: TrackStatus.remote,
          ),
        );
        container.read(librarySelectionProvider.notifier).selectAll([
          localId,
          remoteOutId,
        ]);

        // Remote track is NOT in library -> local-only hide subtitle.
        final specOut = await selectionMenuSpec(container, env());
        expect(
          rowOf(specOut, MenuItemId.hide).subtitle,
          l10n.libraryMenuHideNote,
        );

        // Song names in the order they were picked, not the database's.
        container.read(librarySelectionProvider.notifier)
          ..clear()
          ..selectAll([remoteOutId, localId]);
        final names = (await selectionMenuSpec(
          container,
          env(),
        )).header.noteNames!;
        expect(names.titles, ['Not In Lib', 'Ocean Eyes']);
        expect(names.total, 2);

        // Once added to library -> mixed subtitle.
        await spy.addRemote([remoteOutId], 2000);
        final specIn = await selectionMenuSpec(container, env());
        expect(
          rowOf(specIn, MenuItemId.hide).subtitle,
          '1 local song: keep files · 1 online song: remove',
        );
      },
    );

    test('selectionMenuSpec of only remote songs outside the library omits Advanced file actions', () async {
      final cloudOutId = TrackId(
        await addLibraryTrack(
          db,
          source: cloudSrc,
          locator: 'sub-out',
          title: 'Cloud Outside Library',
          status: TrackStatus.remote,
        ),
      );
      container.read(librarySelectionProvider.notifier).selectAll([cloudOutId]);

      final spec = await selectionMenuSpec(container, env());
      expect(hasRow(spec, MenuItemId.hide), isFalse);
      expect(hasRow(spec, MenuItemId.delete), isFalse);
      expect(hasRow(spec, MenuItemId.libraryRemove), isFalse);
      expect(hasRow(spec, MenuItemId.hide), isFalse);
      expect(hasRow(spec, MenuItemId.delete), isFalse);
      expect(hasRow(spec, MenuItemId.library), isFalse);
    });
  });

  group('loadMenuEnv timeout cleanup and failure logging', () {
    testWidgets(
      'stalled musicFoldersProvider cancels its listener when loadMenuEnv times out',
      (tester) async {
        var cancelled = false;
        final controller = StreamController<List<MusicFolder>>();
        addTearDown(controller.close);
        final container = ProviderContainer(
          overrides: [
            fileManagerProvider.overrideWithValue(_StubFileManager()),
            musicFoldersProvider.overrideWith((ref) {
              ref.onCancel(() => cancelled = true);
              return controller.stream;
            }),
          ],
        );
        addTearDown(container.dispose);

        MenuEnv? loaded;
        unawaited(
          loadMenuEnv(
            container,
            l10n,
            trash: false,
          ).then((value) => loaded = value),
        );
        await tester.pump();
        expect(loaded, isNull);
        expect(cancelled, isFalse);

        await tester.pump(const Duration(seconds: 2));

        expect(loaded, isNotNull);
        expect(loaded!.pathOf(folderRef('Blue')), isNull);
        expect(cancelled, isTrue);
      },
    );

    testWidgets(
      'stalled favoriteTrackIdsProvider cancels its listener after menuLoadLimit',
      (tester) async {
        var cancelled = false;
        final controller = StreamController<Set<TrackId>>();
        addTearDown(controller.close);
        final db = openTestDb();
        addTearDown(db.close);
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            favoriteTrackIdsProvider.overrideWith((ref) {
              ref.onCancel(() => cancelled = true);
              return controller.stream;
            }),
          ],
        );
        addTearDown(container.dispose);

        Object? caught;
        unawaited(
          selectionMenuSpec(
            container,
            env(),
          ).then<void>((_) {}, onError: (Object e) => caught = e),
        );
        await tester.pump();
        expect(cancelled, isFalse);

        await tester.pump(menuLoadLimit);

        expect(caught, isA<TimeoutException>());
        expect(cancelled, isTrue);
      },
    );

    testWidgets(
      'stalled favoriteTrackIdsProvider cancels its listener after menuLoadLimit in songMenuSpec',
      (tester) async {
        var cancelled = false;
        final controller = StreamController<Set<TrackId>>();
        addTearDown(controller.close);
        final db = openTestDb();
        addTearDown(db.close);
        final localSrc = await addSource(db, name: 'Music');
        final id = TrackId(
          await addLibraryTrack(
            db,
            source: localSrc,
            locator: 'song.flac',
            title: 'Ocean Eyes',
            artists: ['Billie Eilish'],
          ),
        );
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            favoriteTrackIdsProvider.overrideWith((ref) {
              ref.onCancel(() => cancelled = true);
              return controller.stream;
            }),
          ],
        );
        addTearDown(container.dispose);

        Object? caught;
        unawaited(
          songMenuSpec(
            container,
            env(),
            trackInfo(id: id.value, title: 'Ocean Eyes'),
            const MenuOrigin.list(),
          ).then<void>((_) {}, onError: (Object e) => caught = e),
        );
        await tester.pump();
        expect(cancelled, isFalse);

        await tester.pump(menuLoadLimit);

        expect(caught, isA<TimeoutException>());
        expect(cancelled, isTrue);
      },
    );

    test('failing musicFoldersProvider logs a library.menu warning with type only and still builds env', () async {
      final records = <LogRecord>[];
      final sub = Logger.root.onRecord.listen((r) {
        if (r.loggerName == 'library.menu') records.add(r);
      });
      addTearDown(sub.cancel);

      final container = ProviderContainer(
        overrides: [
          fileManagerProvider.overrideWithValue(_StubFileManager()),
          musicFoldersProvider.overrideWith(
            (ref) => Stream<List<MusicFolder>>.error(
              StateError('secret-folder-name'),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final loaded = await loadMenuEnv(container, l10n, trash: false);
      expect(loaded.pathOf(folderRef('Blue')), isNull);
      final warnings = records.where((r) => r.level == Level.WARNING);
      expect(warnings, isNotEmpty);
      expect(warnings.first.message, contains('StateError'));
      expect(warnings.first.message, isNot(contains('secret-folder-name')));
    });
  });
}
