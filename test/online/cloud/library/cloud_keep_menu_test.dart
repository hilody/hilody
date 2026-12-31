import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/domain/cloud_source_block.dart';
import 'package:hilody/src/extension/domain/local_copies.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/registry_entries.dart';
import 'package:hilody/src/library/data/cloud/browse/account_browse_runner.dart';
import 'package:hilody/src/library/data/cloud/browse/browse_session_cache.dart';
import 'package:hilody/src/library/data/cloud/browse/browse_track_writer.dart';
import 'package:hilody/src/library/data/cloud/browse/folder_browse_service.dart';
import 'package:hilody/src/library/data/cloud/browse/folder_keep_walk.dart';
import 'package:hilody/src/library/domain/cloud/browse/browse_result.dart';
import 'package:hilody/src/library/domain/cloud/library_folder_cover.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/lookup/online_library_locators.dart';
import 'package:hilody/src/online/state/actions/online_library_state.dart';
import 'package:hilody/src/online/ui/cloud/cloud_kinds.dart';
import 'package:hilody/src/online/ui/cloud/folder/folder_cloud_menu.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_menus.dart';
import 'package:hilody/src/online/ui/cloud/library/cloud_play.dart';
import 'package:hilody/src/online/ui/menus/online_save_flow.dart'
    show guardedKeepIds;
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/testing.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../playback/support/fake_local_copies.dart';
import '../../../support/browse_lookup.dart';
import '../../../support/cloud_kinds.dart';
import '../../../support/memory_settings_store.dart';
import '../../../support/test_cloud_connections.dart';

final _en = lookupAppLocalizations(const Locale('en'));

CloudSongItem _song(String locator) => CloudSongItem(
  accountUid: 'sub-1',
  locator: locator,
  relPath: locator,
  serverTags: CloudSongTags(title: locator),
);

class _Port {
  final targets = <KeepTarget>[];

  LocalCopiesUi get ui => LocalCopiesUi(
    menuRows: (target, _) async {
      targets.add(target);
      return [KeepRow(icon: KIcons.download, title: 'Keep', run: (_) async {})];
    },
  );
}

class _NotInLibrary implements OnlineLibraryLocators {
  @override
  Future<Set<String>> read(String sourceUid, Iterable<String> locators) async =>
      const {};
}

/// Any use of the writer is a failure.
class _NoWriter implements BrowseTrackWriter {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The library writer whose writes always fail.
class _BrokenWriter implements BrowseTrackWriter {
  int writes = 0;

  @override
  Future<List<TrackId>> ensureTrack(
    String accountUid,
    List<CloudSongItem> items, {
    int? priorityIndex,
  }) async {
    writes++;
    throw StateError('disk');
  }

  @override
  Future<List<TrackId>> existingIds(
    String accountUid,
    List<String> locators,
  ) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Viewed extends Notifier<String?> {
  @override
  String? build() => 'sub-1';

  void switchTo(String uid) => state = uid;
}

final _viewed = NotifierProvider<_Viewed, String?>(_Viewed.new);

typedef _Env = ({AppDatabase db, BuildContext context, List<String?> levels});

Future<_Env> _pump(
  WidgetTester tester, {
  _Port? port,
  BrowseTrackWriter? writer,
  Map<String?, FolderBrowsePage> tree = const {},
  SyncPhase phase = SyncPhase.idle,
  LocalCopies? copies,
  Future<Result<FolderBrowsePage, SourceError>> Function(String? folderId)?
  level,
  Future<String?>? coverKey,
  Future<CloudAlbumDetail>? album,
  List<Override> overrides = const [],
}) async {
  final db = openTestDb();
  addTearDown(db.close);
  final source = await addSource(
    db,
    kind: SourceKind.subsonic,
    uid: 'sub-1',
    name: 'Nhà',
  );
  await addMount(db, source, root: 'https://nas.example/');
  final levels = <String?>[];
  final container = ProviderContainer(
    overrides: [
      extensionRegistryProvider.overrideWithValue(testCloudRegistry),
      networkOfflineProvider.overrideWithValue(false),
      appDatabaseProvider.overrideWithValue(db),
      settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      cloudStatusProvider.overrideWith(
        (ref, uid) => Stream.value(CloudSyncStatus(phase)),
      ),
      localLibraryCoverKeyLookupProvider.overrideWithValue(
        (_, {cancel}) async => await coverKey,
      ),
      cloudBrowseCoverProvider.overrideWith((ref, request) async => null),
      cloudFavoriteLocatorsProvider('sub-1')
          .overrideWith((_) => Stream.value(const <String>{})),
      onlineLibraryLocatorsProvider.overrideWithValue(_NotInLibrary()),
      viewedCloudAccountUidProvider('webdav')
          .overrideWith((ref) => ref.watch(_viewed)),
      viewedCloudAccountUidProvider('subsonic')
          .overrideWith((ref) => ref.watch(_viewed)),
      cloudBrowseAuthProvider.overrideWithValue((
        isNeedsLogin: (_) => false,
        reportAuthFailed: (_) {},
      )),
      cloudBrowseTouchProvider.overrideWithValue((_) async {}),
      cloudBrowseLookupProvider.overrideWithValue(
        browseLookup(
          (uid, cancel) => FakeCloudBrowse(
            onAlbum: (_, _) async => Ok(await album!),
            onLevel: (folderId, _, _) async {
              levels.add(folderId);
              if (level != null) return level(folderId);
              return Ok(tree[folderId]!);
            },
          ),
        ),
      ),
      // Without a resolver the account status is not read at all.
      cloudAccountStatesOverride((_) => null),
      localCopiesProvider.overrideWithValue(copies),
      ...overrides,
      if (port != null) localCopiesUiProvider.overrideWithValue(port.ui),
      browseTrackWriterProvider.overrideWithValue(
        writer ?? BrowseTrackWriter(db, traitsOf: testTraitsOf),
      ),
    ],
  );
  addTearDown(container.dispose);
  late BuildContext context;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (c) {
              context = c;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    ),
  );
  return (db: db, context: context, levels: levels);
}

Future<List<String>> _rows(AppDatabase db) async => [
  for (final t in await db.select(db.tracks).get())
    '${t.locator} ${t.inLibrary}',
];

void _openSong(BuildContext context, {CloudKind? kind}) => unawaited(
  openCloudSongMenu(
    context,
    kind: kind ?? subsonicKind,
    accountUid: 'sub-1',
    accountName: 'Nhà',
    song: _song('s-1'),
  ),
);

void _openPage(
  BuildContext context, {
  String? remoteId = 'al-1',
  bool isArtist = false,
  List<CloudSongItem>? songs,
}) => unawaited(
  openCloudPageMenu(
    context,
    kind: subsonicKind,
    accountUid: 'sub-1',
    accountName: 'Nhà',
    remoteId: remoteId,
    title: 'Tides',
    isPlaylist: false,
    isArtist: isArtist,
    loadSongs: ({onFailed}) async => songs,
    onShuffle: () {},
  ),
);

void _openFolder(BuildContext context, LibraryFolderCover cover) => unawaited(
  openCloudFolderMenu(
    context,
    kind: webdavKind,
    accountUid: 'sub-1',
    accountName: 'Cloud',
    folder: const CloudFolder(id: 'a', name: 'Albums'),
    cover: cover,
    trail: const [],
  ),
);

Future<void> _openAdvanced(WidgetTester tester) async {
  await tester.ensureVisible(find.text(_en.libraryMenuAdvanced));
  await tester.pumpAndSettle();
  await tester.tap(find.text(_en.libraryMenuAdvanced));
  await tester.pumpAndSettle();
}

/// [row] sits under [above].
void _expectUnder(WidgetTester tester, String above, String row) => expect(
  tester.getTopLeft(find.text(row)).dy,
  greaterThan(tester.getTopLeft(find.text(above)).dy),
);

void main() {
  testWidgets('without an extension a song menu reads nothing for it', (
    tester,
  ) async {
    final env = await _pump(tester, writer: _NoWriter());
    _openSong(env.context);
    await tester.pumpAndSettle();
    expect(find.text(_en.libraryMenuAddToLibrary), findsOneWidget);
    expect(find.text('Keep'), findsNothing);
  });

  testWidgets('song: the row is under the library row, opening writes '
      'nothing, loadIds makes the row outside the library', (tester) async {
    final port = _Port();
    final env = await _pump(tester, port: port);
    _openSong(env.context);
    await tester.pumpAndSettle();
    _expectUnder(tester, _en.libraryMenuAddToLibrary, 'Keep');
    final target = port.targets.single;
    expect(target.trackIds, isEmpty);
    expect((target.kind, target.key, target.title), (null, null, 's-1'));
    expect(await _rows(env.db), isEmpty);

    final ids = await tester.runAsync(target.loadIds!);
    expect(ids, hasLength(1));
    expect(await _rows(env.db), ['s-1 0']);

    // The row is there now, so the next menu names it.
    Navigator.of(env.context).pop();
    await tester.pumpAndSettle();
    _openSong(env.context);
    await tester.pumpAndSettle();
    expect(port.targets.last.trackIds, ids);
  });

  testWidgets('a song with a local copy shows no blocked line', (tester) async {
    final copies = FakeLocalCopies();
    final env = await _pump(
      tester,
      phase: SyncPhase.needsLogin,
      copies: copies,
    );
    _openSong(env.context);
    await tester.pumpAndSettle();
    final blocked = find.text('${_en.cloudLogin} · Nhà');
    expect(blocked, findsOneWidget);
    Navigator.of(env.context).pop();
    await tester.pumpAndSettle();

    final ids = await tester.runAsync(
      () => BrowseTrackWriter(
        env.db,
        traitsOf: testTraitsOf,
      ).ensureTrack('sub-1', [_song('s-1')]),
    );
    copies.ready = {
      ids!.single.value: const LocalCopyFile(fileName: 'x.mp3', format: 'mp3'),
    };
    _openSong(env.context);
    await tester.pumpAndSettle();
    expect(blocked, findsNothing);
  });

  for (final lapsed in [true, false]) {
    testWidgets('a locked source with a local copy, lapsed $lapsed', (
      tester,
    ) async {
      final copies = FakeLocalCopies();
      final env = await _pump(
        tester,
        copies: copies,
        overrides: [
          cloudSourceBlockProvider.overrideWith(
            (_, _) => CloudSourceBlock.locked,
          ),
          cloudSourceLapsedProvider.overrideWith((_, _) => lapsed),
        ],
      );
      final ids = await tester.runAsync(
        () => BrowseTrackWriter(
          env.db,
          traitsOf: testTraitsOf,
        ).ensureTrack('sub-1', [_song('s-1')]),
      );
      copies.ready = {
        ids!.single.value: const LocalCopyFile(
          fileName: 'x.mp3',
          format: 'mp3',
        ),
      };
      _openSong(env.context);
      await tester.pumpAndSettle();
      expect(
        find.text('${_en.onlineSourcesLockedHint} · Nhà'),
        lapsed ? findsNothing : findsOneWidget,
      );
    });
  }

  testWidgets('album page: under the library row, ids in the order of the '
      'songs, one run at a time', (tester) async {
    final port = _Port();
    final env = await _pump(tester, port: port);
    _openPage(env.context, songs: [_song('b'), _song('a')]);
    await tester.pumpAndSettle();
    _expectUnder(tester, _en.libraryMenuAddToLibrary, 'Keep');
    _expectUnder(tester, 'Keep', _en.onlineSaveAsNewPlaylist);
    final target = port.targets.single;
    expect(target.trackIds, isEmpty);
    expect(
      (target.kind, target.key, target.title),
      ('album', 'sub-1:al-1', 'Tides'),
    );
    expect(await _rows(env.db), isEmpty);

    final both = await tester.runAsync(
      () => Future.wait([target.loadIds!(), target.loadIds!()]),
    );
    expect(both![1], isNull);
    final byId = {
      for (final t in await env.db.select(env.db.tracks).get()) t.id: t.locator,
    };
    expect([for (final id in both[0]!) byId[id]], ['b', 'a']);
  });

  for (final (name, open) in <(String, void Function(BuildContext))>[
    ('page', (context) => _openPage(context)),
    (
      'card',
      (context) => unawaited(
        openCloudCardMenu(
          context,
          kind: subsonicKind,
          accountUid: 'sub-1',
          accountName: 'Nhà',
          id: 'al-1',
          title: 'Tides',
          isPlaylist: false,
        ),
      ),
    ),
  ]) {
    testWidgets('album $name menu asks for the rows beside its other reads', (
      tester,
    ) async {
      final port = _Port();
      final cover = Completer<String?>();
      final env = await _pump(tester, port: port, coverKey: cover.future);
      open(env.context);
      await tester.pump();
      expect(port.targets, hasLength(1));
      cover.complete(null);
      await tester.pumpAndSettle();
      if (name == 'card') await _openAdvanced(tester);
      expect(find.text('Keep'), findsOneWidget);
    });
  }

  testWidgets('an album and a playlist with one id are kept side by side', (
    tester,
  ) async {
    final port = _Port();
    final env = await _pump(tester, port: port);
    for (final isPlaylist in [false, true]) {
      unawaited(
        openCloudPageMenu(
          env.context,
          kind: subsonicKind,
          accountUid: 'sub-1',
          accountName: 'Nhà',
          remoteId: '12',
          title: 'Tides',
          isPlaylist: isPlaylist,
          loadSongs: ({onFailed}) async => [_song('a')],
          onShuffle: () {},
        ),
      );
      await tester.pumpAndSettle();
      Navigator.of(env.context).pop();
      await tester.pumpAndSettle();
    }
    final ids = await tester.runAsync(
      () => Future.wait([for (final t in port.targets) t.loadIds!()]),
    );
    expect(ids, [hasLength(1), hasLength(1)]);
    // Lets the database close its query streams.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('an artist page and a page without a server id have no row', (
    tester,
  ) async {
    final port = _Port();
    final env = await _pump(tester, port: port);
    _openPage(env.context, isArtist: true);
    await tester.pumpAndSettle();
    Navigator.of(env.context).pop();
    await tester.pumpAndSettle();
    _openPage(env.context, remoteId: null);
    await tester.pumpAndSettle();
    expect(find.text('Keep'), findsNothing);
    expect(port.targets, isEmpty);
  });

  testWidgets('playlist card: the row is under Advanced', (tester) async {
    final port = _Port();
    final env = await _pump(tester, port: port, writer: _NoWriter());
    unawaited(
      openCloudCardMenu(
        env.context,
        kind: subsonicKind,
        accountUid: 'sub-1',
        accountName: 'Nhà',
        id: 'pl-1',
        title: 'Road',
        isPlaylist: true,
      ),
    );
    await tester.pumpAndSettle();
    _expectUnder(tester, _en.libraryMenuAddToLibrary, _en.onlineSaveAsPlaylist);
    expect(find.text('Keep'), findsNothing);
    await _openAdvanced(tester);
    expect(find.text('Keep'), findsOneWidget);
    final target = port.targets.single;
    expect(target.trackIds, isEmpty);
    expect(
      (target.kind, target.key, target.title),
      ('playlist', 'sub-1:pl-1', 'Road'),
    );
  });

  for (final (name, cover, above) in <(String, LibraryFolderCover, String)>[
    ('not added', NoCover(), _en.cloudFolderMenuAdd),
    ('added', InLibrary(), _en.cloudFolderMenuRemove),
    ('covered', InLibraryVia(''), _en.cloudFolderMenuAdd),
  ]) {
    testWidgets('folder, $name: the row is under the library row and reads '
        'nothing until chosen', (tester) async {
      final port = _Port();
      final env = await _pump(
        tester,
        port: port,
        tree: {
          'a': FolderBrowsePage(folders: const [], files: [_song('a/1')]),
        },
      );
      _openFolder(env.context, cover);
      await tester.pumpAndSettle();
      _expectUnder(tester, above, 'Keep');
      final target = port.targets.single;
      expect(target.trackIds, isEmpty);
      expect(
        (target.kind, target.key, target.title),
        ('folder', 'sub-1:a', 'Albums'),
      );
      expect(env.levels, isEmpty);
      final ids = await tester.runAsync(target.loadIds!);
      expect(ids, hasLength(1));
    });
  }

  for (final (count, kept) in [(0, false), (1000, true), (1001, false)]) {
    testWidgets('a folder of $count songs', (tester) async {
      final port = _Port();
      final env = await _pump(
        tester,
        port: port,
        tree: {
          'a': FolderBrowsePage(
            folders: const [],
            files: [for (var i = 0; i < count; i++) _song('a/$i')],
          ),
        },
      );
      _openFolder(env.context, NoCover());
      await tester.pumpAndSettle();
      final ids = await tester.runAsync(port.targets.single.loadIds!);
      await tester.pumpAndSettle();
      expect(ids?.length, kept ? count : null);
      expect(await _rows(env.db), hasLength(kept ? count : 0));
      if (!kept) {
        expect(
          find.text(
            count == 0 ? _en.libraryNothingToPlay : _en.cloudFolderKeepTooMany,
          ),
          findsOneWidget,
        );
      }
    });
  }

  testWidgets('a folder with too many subfolders says so', (tester) async {
    final port = _Port();
    final env = await _pump(
      tester,
      port: port,
      tree: {
        'a': FolderBrowsePage(
          folders: [
            for (var i = 0; i < 1001; i++) CloudFolder(id: 'f$i', name: 'f'),
          ],
          files: [_song('a/1')],
        ),
      },
    );
    _openFolder(env.context, NoCover());
    await tester.pumpAndSettle();
    expect(await tester.runAsync(port.targets.single.loadIds!), isNull);
    await tester.pumpAndSettle();
    expect(find.text(_en.cloudFolderKeepTooManyFolders), findsOneWidget);
    expect(await _rows(env.db), isEmpty);
  });

  testWidgets('a song of a scanned source has the keep row and no library '
      'row', (tester) async {
    final env = await _pump(tester, port: _Port());
    _openSong(env.context, kind: webdavKind);
    await tester.pumpAndSettle();
    expect(find.text(_en.libraryMenuAddToLibrary), findsNothing);
    expect(find.text('Keep'), findsOneWidget);
  });

  for (final (name, open) in <(String, void Function(BuildContext))>[
    ('song', _openSong),
    ('folder', (context) => _openFolder(context, NoCover())),
  ]) {
    testWidgets('$name: a failed write says so once and frees the lock', (
      tester,
    ) async {
      final port = _Port();
      final writer = _BrokenWriter();
      final env = await _pump(
        tester,
        port: port,
        writer: writer,
        tree: {
          'a': FolderBrowsePage(folders: const [], files: [_song('a/1')]),
        },
      );
      open(env.context);
      await tester.pumpAndSettle();
      Navigator.of(env.context).pop();
      await tester.pumpAndSettle();
      for (var run = 1; run <= 2; run++) {
        expect(await port.targets.single.loadIds!(), isNull);
        await tester.pumpAndSettle();
        expect(find.text(_en.libraryActionFailed), findsOneWidget);
        expect(writer.writes, run);
      }
    });
  }

  for (final (kind, message) in [
    (SourceErrorKind.offline, _en.cloudOfflineTitle),
    (SourceErrorKind.authFailed, _en.cloudAccountNeedsLoginTitle('Cloud')),
    (SourceErrorKind.timeout, _en.libraryActionFailed),
  ]) {
    testWidgets('folder: ${kind.name} says its own message', (tester) async {
      final port = _Port();
      final env = await _pump(
        tester,
        port: port,
        level: (_) async => Err(SourceError(kind)),
      );
      _openFolder(env.context, NoCover());
      await tester.pumpAndSettle();
      Navigator.of(env.context).pop();
      await tester.pumpAndSettle();
      expect(await port.targets.single.loadIds!(), isNull);
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      expect(await _rows(env.db), isEmpty);
    });
  }

  // Nothing but the keep itself listens to the services here: the pushed page
  // is a bare one.
  for (final from in ['folder', 'album card', 'album page']) {
    for (final switched in [false, true]) {
      // A page menu already holds its songs: no account read to stop.
      if (switched && from == 'album page') continue;
      final does = switched ? 'the account changes' : 'the page is left';
      testWidgets('$from: $does mid-read', (tester) async {
        final port = _Port();
        final held = Completer<void>();
        final songs = [_song('a/1'), _song('a/2')];
        final env = await _pump(
          tester,
          port: port,
          album: held.future.then(
            (_) => CloudAlbumDetail(
              album: const CloudAlbumCard(
                accountUid: 'sub-1',
                id: 'al-1',
                title: 'Tides',
              ),
              songs: songs,
            ),
          ),
          level: (_) async {
            await held.future;
            return Ok(FolderBrowsePage(folders: const [], files: songs));
          },
        );
        late BuildContext page;
        unawaited(
          Navigator.of(env.context).push(
            MaterialPageRoute<void>(
              builder: (_) => Scaffold(
                body: Builder(
                  builder: (c) {
                    page = c;
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        switch (from) {
          case 'folder':
            _openFolder(page, NoCover());
          case 'album card':
            unawaited(
              openCloudCardMenu(
                page,
                kind: subsonicKind,
                accountUid: 'sub-1',
                accountName: 'Nhà',
                id: 'al-1',
                title: 'Tides',
                isPlaylist: false,
              ),
            );
          default:
            unawaited(
              openCloudPageMenu(
                page,
                kind: subsonicKind,
                accountUid: 'sub-1',
                accountName: 'Nhà',
                remoteId: 'al-1',
                title: 'Tides',
                isPlaylist: false,
                loadSongs: ({onFailed}) => held.future.then((_) => songs),
                onShuffle: () {},
              ),
            );
        }
        await tester.pumpAndSettle();
        Navigator.of(env.context).pop();
        await tester.pumpAndSettle();
        final ids = port.targets.single.loadIds!();
        await tester.pump();
        Navigator.of(env.context).pop();
        await tester.pumpAndSettle();
        if (switched) {
          ProviderScope.containerOf(env.context)
              .read(_viewed.notifier)
              .switchTo('other');
          await tester.pumpAndSettle();
          expect(find.text(_en.libraryActionFailed), findsOneWidget);
          expect(find.byType(SnackBar), findsOneWidget);
        }
        held.complete();
        await tester.pumpAndSettle();
        expect((await ids)?.length, switched ? null : 2);
        expect(await _rows(env.db), hasLength(switched ? 0 : 2));
      });
    }
  }

  group('reading bar', () {
    final bar = find.text(_en.cloudKeepReading);

    /// A guarded read that ends when the test says.
    ({
      Future<List<int>?> Function() run,
      List<CancelToken> tokens,
      Completer<List<int>?> read,
    })
    guarded(BuildContext context) {
      final read = Completer<List<int>?>();
      final tokens = <CancelToken>[];
      final run = guardedKeepIds(
        ProviderScope.containerOf(context),
        context,
        'x',
        (cancel) {
          tokens.add(cancel);
          return read.future;
        },
      );
      return (run: run, tokens: tokens, read: read);
    }

    testWidgets('none for a read under a second', (tester) async {
      final env = await _pump(tester);
      final keep = guarded(env.context);
      final ids = keep.run();
      await tester.pump(const Duration(milliseconds: 900));
      expect(bar, findsNothing);
      keep.read.complete([1]);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(bar, findsNothing);
      expect(await ids, [1]);
    });

    testWidgets('after a second, gone when the read ends', (tester) async {
      final env = await _pump(tester);
      final keep = guarded(env.context);
      final ids = keep.run();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(bar, findsOneWidget);
      // It stays past the time of an ordinary bar.
      await tester.pump(const Duration(seconds: 30));
      expect(bar, findsOneWidget);
      keep.read.complete([1]);
      await tester.pumpAndSettle();
      expect(bar, findsNothing);
      expect(await ids, [1]);
    });

    testWidgets('Cancel gives null at once and drops the late result', (
      tester,
    ) async {
      final env = await _pump(tester);
      final keep = guarded(env.context);
      var done = false;
      List<int>? ids = [0];
      unawaited(
        keep.run().then((v) {
          ids = v;
          done = true;
        }),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onlineSaveCancel));
      await tester.pumpAndSettle();
      expect(done, isTrue);
      expect(ids, isNull);
      expect(keep.tokens.single.isCancelled, isTrue);
      expect(find.byType(SnackBar), findsNothing);

      // The lock is free, and the old read ending changes nothing.
      unawaited(keep.run());
      expect(keep.tokens, hasLength(2));
      keep.read.complete([1]);
      await tester.pumpAndSettle();
      expect(ids, isNull);
    });

    testWidgets('a second call brings a swiped bar back', (tester) async {
      final env = await _pump(tester);
      final keep = guarded(env.context);
      final first = keep.run();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      await tester.drag(bar, const Offset(0, 200));
      await tester.pumpAndSettle();
      expect(bar, findsNothing);
      expect(keep.tokens.single.isCancelled, isFalse);

      expect(await keep.run(), isNull);
      await tester.pumpAndSettle();
      expect(bar, findsOneWidget);
      expect(keep.tokens, hasLength(1));
      keep.read.complete([1]);
      await tester.pumpAndSettle();
      expect(bar, findsNothing);
      expect(await first, [1]);
    });

    for (final persistent in [false, true]) {
      testWidgets('another bar (persistent: $persistent) is left alone', (
        tester,
      ) async {
        final env = await _pump(tester);
        final keep = guarded(env.context);
        unawaited(keep.run());
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        showAppSnackBar(env.context, 'other', persistent: persistent);
        await tester.pumpAndSettle();
        keep.read.complete([1]);
        await tester.pumpAndSettle();
        expect(find.text('other'), findsOneWidget);
        expect(bar, findsNothing);
      });
    }

    testWidgets('a read ending while its bar waits its turn leaves none', (
      tester,
    ) async {
      final env = await _pump(tester);
      final keep = guarded(env.context);
      showAppSnackBar(env.context, 'before');
      await tester.pumpAndSettle();
      unawaited(keep.run());
      await tester.pump(const Duration(seconds: 1));
      // The bar in front is still leaving.
      keep.read.complete([1]);
      await tester.pumpAndSettle();
      expect(bar, findsNothing);
    });

    testWidgets('leaving the page keeps the bar and the read', (tester) async {
      final env = await _pump(tester);
      late BuildContext page;
      unawaited(
        Navigator.of(env.context).push(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              body: Builder(
                builder: (c) {
                  page = c;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final keep = guarded(page);
      final ids = keep.run();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      Navigator.of(env.context).pop();
      await tester.pumpAndSettle();
      expect(bar, findsOneWidget);
      expect(keep.tokens.single.isCancelled, isFalse);
      keep.read.complete([1]);
      await tester.pumpAndSettle();
      expect(bar, findsNothing);
      expect(await ids, [1]);
    });

    testWidgets('folder: Cancel stops the walk and writes nothing', (
      tester,
    ) async {
      final port = _Port();
      final held = Completer<FolderBrowsePage>();
      final env = await _pump(
        tester,
        port: port,
        writer: _NoWriter(),
        level: (_) async => Ok(await held.future),
      );
      _openFolder(env.context, NoCover());
      await tester.pumpAndSettle();
      Navigator.of(env.context).pop();
      await tester.pumpAndSettle();
      final ids = port.targets.single.loadIds!();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_en.onlineSaveCancel));
      await tester.pumpAndSettle();
      expect(await ids, isNull);
      held.complete(
        FolderBrowsePage(
          folders: const [CloudFolder(id: 'b', name: 'b')],
          files: [_song('a/1')],
        ),
      );
      await tester.pumpAndSettle();
      expect(env.levels, ['a']);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('folder: a failure shows its message, not the reading bar', (
      tester,
    ) async {
      final port = _Port();
      final held = Completer<void>();
      final env = await _pump(
        tester,
        port: port,
        writer: _NoWriter(),
        level: (_) async {
          await held.future;
          return const Err(SourceError(SourceErrorKind.protocol));
        },
      );
      _openFolder(env.context, NoCover());
      await tester.pumpAndSettle();
      Navigator.of(env.context).pop();
      await tester.pumpAndSettle();
      final ids = port.targets.single.loadIds!();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(bar, findsOneWidget);
      held.complete();
      await tester.pumpAndSettle();
      expect(await ids, isNull);
      expect(bar, findsNothing);
      expect(find.text(_en.libraryActionFailed), findsOneWidget);
    });
  });

  group('walk', () {
    Future<BrowseResult<List<CloudSongItem>?>> walk(
      Future<Result<FolderBrowsePage, SourceError>> Function(
        String? folderId,
        String? token,
      )
      level,
    ) {
      final db = openTestDb();
      addTearDown(db.close);
      final runner = AccountBrowseRunner(
        networkCost: () => NetworkCostLevel.unmetered,
        isNeedsLogin: (_) => false,
        reportAuthFailed: (_) {},
      )..setViewedAccount('sub-1');
      addTearDown(runner.dispose);
      final service = FolderBrowseService(
        runner: runner,
        cache: BrowseSessionCache(),
        db: db,
        browseFor: (_, _) =>
            FakeCloudBrowse(onLevel: (id, token, _) => level(id, token)),
        liveLibraryFolderKeys: (_) => const {},
        touch: (_) => fail('a walk must not reorder the accounts'),
      );
      addTearDown(service.dispose);
      return walkFolderSongs(
        service,
        'sub-1',
        'a',
        max: 1000,
        cancel: CancelToken(),
      );
    }

    CloudFolder folder(String id) => CloudFolder(id: id, name: id);

    test('tree order, every page, no loop, each song once', () async {
      final result = await walk(
        (id, token) async => Ok(switch ((id, token)) {
          ('a', null) => FolderBrowsePage(
            folders: [folder('b')],
            files: [_song('1')],
            nextPageToken: 'p2',
          ),
          ('a', 'p2') => FolderBrowsePage(
            folders: [folder('c')],
            files: [_song('2')],
          ),
          ('b', _) => FolderBrowsePage(
            folders: [folder('d'), folder('a')],
            files: [_song('3'), _song('1')],
          ),
          ('d', _) => FolderBrowsePage(folders: const [], files: [_song('4')]),
          _ => FolderBrowsePage(folders: [folder('b')], files: [_song('5')]),
        }),
      );
      expect(
        [
          for (final s in (result as BrowseItems<List<CloudSongItem>?>).value!)
            s.locator,
        ],
        ['4', '3', '1', '5', '2'],
      );
    });

    List<CloudSongItem>? items(BrowseResult<List<CloudSongItem>?> result) =>
        (result as BrowseItems<List<CloudSongItem>?>).value;

    test('over the song cap on a page: no further call', () async {
      var calls = 0;
      final result = await walk((id, _) async {
        calls++;
        return Ok(
          FolderBrowsePage(
            folders: id == 'a'
                ? [for (var i = 0; i < 3000; i++) folder('f$i')]
                : const [],
            files: id == 'a'
                ? [for (var i = 0; i < 1001; i++) _song('$i')]
                : const [],
          ),
        );
      });
      expect(items(result), hasLength(1001));
      expect(calls, 1);
    });

    test('songs of the levels above count before their folders end', () async {
      var calls = 0;
      final result = await walk((id, _) async {
        calls++;
        return Ok(
          FolderBrowsePage(
            folders: [folder('$id/b'), folder('$id/c')],
            files: [for (var i = 0; i < 600; i++) _song('$id/$i')],
          ),
        );
      });
      expect(items(result)!.length, greaterThan(1000));
      expect(calls, 2);
    });

    for (final (depth, read) in [(32, true), (33, false)]) {
      test('a chain $depth levels under the folder', () async {
        var calls = 0;
        final result = await walk((id, _) async {
          final level = calls++;
          return Ok(
            FolderBrowsePage(
              folders: level < depth ? [folder('$id/x')] : const [],
              files: [_song(id!)],
            ),
          );
        });
        expect(items(result)?.length, read ? depth + 1 : null);
        expect(calls, 33);
      });
    }

    for (final (count, calls, read) in [(1000, 1001, true), (1001, 1, false)]) {
      test('$count subfolders', () async {
        var made = 0;
        final result = await walk((id, _) async {
          made++;
          return Ok(
            FolderBrowsePage(
              folders: id == 'a'
                  ? [for (var i = 0; i < count; i++) folder('f$i')]
                  : const [],
              files: const [],
            ),
          );
        });
        expect(items(result), read ? isEmpty : isNull);
        expect(made, calls);
      });
    }

    test('a failure in the middle gives no songs at all', () async {
      final result = await walk(
        (id, _) async => id == 'a'
            ? Ok(FolderBrowsePage(folders: [folder('b')], files: [_song('1')]))
            : const Err(SourceError(SourceErrorKind.offline)),
      );
      expect(result, isA<BrowseOffline<List<CloudSongItem>?>>());
    });
  });
}
