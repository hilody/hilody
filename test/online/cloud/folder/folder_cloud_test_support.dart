import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/remote_library_folders.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/data/cloud/browse/browse_track_writer.dart';
import 'package:hilody/src/library/data/cloud/cloud_account_repository.dart';
import 'package:hilody/src/library/domain/cloud/cloud_account_prefs.dart';
import 'package:hilody/src/library/state/browse/song_list_providers.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/cloud/cloud_sync_controller.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/online/ui/cloud/cloud_kinds.dart';
import 'package:hilody/src/online/ui/cloud/page/cloud_page.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/browse_lookup.dart';
import '../../../database/support/test_db.dart';
import '../../../support/cloud_kinds.dart';
import '../../../support/fake_favorites.dart';
import '../../../support/fake_playback_commands.dart';
import '../../../support/memory_settings_store.dart';
import '../../../support/test_cloud_connections.dart';

CloudSongItem webDavFile(
  String accountUid,
  String locator, {
  String? relPath,
  String? revision,
  int? sizeBytes,
}) => CloudSongItem(
  accountUid: accountUid,
  locator: locator,
  relPath: relPath ?? locator,
  revision: revision ?? 'rev:$locator',
  sizeBytes: sizeBytes ?? 4096,
);

class FakeFolderNetworkCost implements NetworkCost {
  FakeFolderNetworkCost([this._current = NetworkCostLevel.unmetered]);

  NetworkCostLevel _current;
  final _changes = StreamController<NetworkCostLevel>.broadcast();

  @override
  NetworkCostLevel get current => _current;

  @override
  Stream<NetworkCostLevel> get changes => _changes.stream;

  void setLevel(NetworkCostLevel level) {
    _current = level;
    _changes.add(level);
  }

  @override
  Future<void> dispose() => _changes.close();
}

class FakeFolderSync extends Fake implements CloudSyncController, AccountSync {
  FakeFolderSync([Map<String, CloudSyncStatus>? initial])
    : _statuses = Map.of(initial ?? const {});

  final Map<String, CloudSyncStatus> _statuses;
  final _controllers = <String, StreamController<CloudSyncStatus>>{};
  final List<({String uid, Set<String>? keys})> scanRequests = [];
  final List<String> authFailures = [];

  @override
  CloudSyncStatus status(String uid) =>
      _statuses[uid] ?? const CloudSyncStatus(SyncPhase.idle);

  @override
  Stream<CloudSyncStatus> watch(String uid) async* {
    yield status(uid);
    final ctrl = _controllers.putIfAbsent(
      uid,
      () => StreamController<CloudSyncStatus>.broadcast(),
    );
    yield* ctrl.stream;
  }

  final List<({String uid, Set<String>? keys})> triggers = [];
  Future<void> Function(String uid)? onTrigger;

  @override
  Future<void> trigger(String uid, {Set<String>? keys}) async {
    triggers.add((uid: uid, keys: keys));
    await onTrigger?.call(uid);
  }

  final List<String> fullRescans = [];
  final List<String> meteredRescans = [];

  @override
  Future<void> fullRescan(String uid, {bool allowMetered = false}) async {
    fullRescans.add(uid);
    if (allowMetered) meteredRescans.add(uid);
  }

  @override
  void reportAuthFailed(String uid) {
    authFailures.add(uid);
    setStatus(uid, const CloudSyncStatus(SyncPhase.needsLogin));
  }

  @override
  void clearAuthFailed(String uid) {
    setStatus(uid, const CloudSyncStatus(SyncPhase.idle));
  }

  @override
  void reportReachable(String uid) {
    final current = status(uid);
    if (current.phase == SyncPhase.failed &&
        current.error?.kind != SourceErrorKind.offline) {
      setStatus(uid, const CloudSyncStatus(SyncPhase.idle));
    }
  }

  @override
  Future<T> exclusive<T>(String uid, Future<T> Function() change) => change();

  @override
  void requestFull(String uid, {Set<String>? keys}) {
    scanRequests.add((uid: uid, keys: keys));
  }

  void setStatus(String uid, CloudSyncStatus next) {
    _statuses[uid] = next;
    _controllers[uid]?.add(next);
  }

  Future<void> close() async {
    for (final c in _controllers.values) {
      await c.close();
    }
  }
}

class _NoopAccountEvents implements AccountEvents {
  @override
  Future<void> prune(Set<String> live) async {}

  @override
  Future<void> select(String kind, String uid) async {}

  @override
  Future<void> touch(String uid) async {}
}

class FakeFolderBrowse implements FolderCloudBrowse {
  FakeFolderBrowse({
    this.supportsServerSearch = false,
    required this.onLevel,
    this.onSearch,
  });

  @override
  final bool supportsServerSearch;

  final Future<Result<FolderBrowsePage, SourceError>> Function(
    String? folderId,
    String? pageToken,
    CancelToken cancel,
  )
  onLevel;

  final Future<Result<FolderBrowsePage, SourceError>> Function(
    String query,
    String? pageToken,
    CancelToken cancel,
  )?
  onSearch;

  final List<({String? folderId, String? pageToken})> levelCalls = [];
  final List<({String query, String? pageToken})> searchCalls = [];

  @override
  Future<Result<FolderBrowsePage, SourceError>> level(
    String? folderId, {
    String? pageToken,
    required CancelToken cancel,
  }) {
    levelCalls.add((folderId: folderId, pageToken: pageToken));
    return onLevel(folderId, pageToken, cancel);
  }

  @override
  Future<Result<FolderBrowsePage, SourceError>> searchFolders(
    String query, {
    String? pageToken,
    required CancelToken cancel,
  }) {
    searchCalls.add((query: query, pageToken: pageToken));
    final handler = onSearch;
    if (handler == null) {
      throw UnsupportedError('Server search not configured');
    }
    return handler(query, pageToken, cancel);
  }
}

class FolderCloudEnv {
  FolderCloudEnv({
    required this.db,
    required this.container,
    required this.router,
    required this.repo,
    required this.network,
    required this.sync,
    required this.playback,
    required this.favorites,
    required this.sourceIds,
    required this.pushed,
  });

  final AppDatabase db;
  final ProviderContainer container;
  final GoRouter router;
  final CloudAccountRepository repo;
  final FakeFolderNetworkCost network;
  final FakeFolderSync sync;
  final FakePlaybackCommands playback;
  final FakeFavorites favorites;
  final Map<String, int> sourceIds;
  final List<String> pushed;

  Future<List<String>> liveFolderKeys(String uid) async {
    final sourceId = sourceIds[uid]!;
    final folders = await liveRemoteLibraryFolders(db, sourceId);
    return [for (final f in folders) f.folderKey];
  }
}

Future<int> insertWebDavAccount(
  AppDatabase db, {
  required String uid,
  required String name,
  String root = 'https://192.168.1.20/remote.php/dav/files/an',
  List<String> libraryFolderKeys = const [],
}) async {
  const now = 1000;
  final sourceId = await db
      .into(db.sources)
      .insert(
        SourcesCompanion.insert(
          uid: uid,
          kind: SourceKind.webdav,
          name: name,
          account: const Value('an'),
          root: Value(root),
          configJson: const Value('{}'),
          addedAt: now,
          updatedAt: now,
        ),
      );
  await db
      .into(db.sourceMounts)
      .insert(
        SourceMountsCompanion.insert(
          sourceId: Value(sourceId),
          enabled: const Value(true),
          addedAt: now,
        ),
      );
  for (final key in libraryFolderKeys) {
    await addRemoteLibraryFolder(db, sourceId, key, key, now);
  }
  return sourceId;
}

Future<void> insertScannedWebDavTrack(
  AppDatabase db, {
  required int sourceId,
  required String uid,
  required String locator,
  required String title,
  required String artist,
  int durationMs = 200000,
  String? coverKey,
}) async {
  const now = 2000;
  await db
      .into(db.tracks)
      .insert(
        TracksCompanion.insert(
          uid: uid,
          sourceId: sourceId,
          locator: locator,
          relPath: locator,
          title: title,
          titleSort: Value(title.toLowerCase()),
          artist: Value(artist),
          artistSort: Value(artist.toLowerCase()),
          durationMs: Value(durationMs),
          coverKey: Value(coverKey),
          tagsVersion: const Value(1),
          status: const Value(TrackStatus.present),
          lib: const Value(1),
          addedAt: now,
          updatedAt: now,
        ),
      );
}

Future<FolderCloudEnv> pumpFolderCloudPage(
  WidgetTester tester, {
  required Map<String, FakeFolderBrowse> adapters,
  List<({String uid, String name, List<String> libraryKeys})>? accounts,
  NetworkCostLevel networkLevel = NetworkCostLevel.unmetered,
  Map<String, CloudSyncStatus> statuses = const {},
  double width = 412,
  double height = 840,
  double textScale = 1,
  Brightness brightness = Brightness.light,
  bool disableAnimations = false,
  bool settle = true,
  CloudKind? kind,
  List<Override> extraOverrides = const [],
  Future<void> Function(AppDatabase db, Map<String, int> sourceIds)? seedDb,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final db = openTestDb();
  addTearDown(db.close);

  final accountSpecs =
      accounts ??
      [(uid: 'dav-1', name: 'Nextcloud', libraryKeys: const <String>[])];
  final sourceIds = <String, int>{};
  for (var i = 0; i < accountSpecs.length; i++) {
    final spec = accountSpecs[i];
    sourceIds[spec.uid] = await insertWebDavAccount(
      db,
      uid: spec.uid,
      name: spec.name,
      root: 'https://192.168.1.20/dav/${spec.uid}',
      libraryFolderKeys: spec.libraryKeys,
    );
  }
  if (seedDb != null) {
    await seedDb(db, sourceIds);
  }

  final settings = MemorySettingsStore();
  await settings.write('online.cloudKind', 'webdav');
  if (accountSpecs.isNotEmpty) {
    await settings.write(
      'cloud.accounts',
      const CloudAccountPrefs()
          .select('webdav', accountSpecs.first.uid, 2000)
          .toJson(),
    );
  }
  final network = FakeFolderNetworkCost(networkLevel);
  final sync = FakeFolderSync(statuses);
  final playback = FakePlaybackCommands();
  final favorites = FakeFavorites();
  final repo = CloudAccountRepository(
    db,
    testCloudConnections(
      (kind, request) =>
          throw UnsupportedError('connect not used in folder browse tests'),
    ),
    sync,
    _NoopAccountEvents(),
  );
  addTearDown(() async {
    await network.dispose();
    await sync.close();
  });

  final container = ProviderContainer(
    overrides: [
      extensionRegistryProvider.overrideWithValue(
        kind == null
            ? testCloudRegistry
            : (ExtensionRegistry()..addCloudSource(kind.entry)),
      ),
      appDatabaseProvider.overrideWithValue(db),
      // No timer may outlive a widget test.
      browseRefreshIntervalProvider.overrideWithValue(Duration.zero),
      settingsStoreProvider.overrideWithValue(settings),
      networkCostProvider.overrideWithValue(network),
      cloudSyncProvider.overrideWithValue(sync),
      cloudAccountRepositoryProvider.overrideWithValue(repo),
      playbackCommandsProvider.overrideWithValue(playback),
      favoritesControllerProvider.overrideWithValue(favorites),
      browseTrackWriterProvider.overrideWithValue(
        BrowseTrackWriter(db, traitsOf: testTraitsOf),
      ),
      cloudBrowseLookupProvider.overrideWithValue(
        browseLookup((uid, cancel) async => adapters[uid]),
      ),
      cloudBrowseTouchProvider.overrideWithValue((uid) async {}),
      localLibraryCoverLookupProvider.overrideWithValue(
        (req, {cancel}) async => null,
      ),
      localLibraryCoverKeyLookupProvider.overrideWithValue(
        (req, {cancel}) async => null,
      ),
      ...extraOverrides,
    ],
  );
  addTearDown(container.dispose);

  final pushed = <String>[];
  final sourcesFocus = FocusNode();
  addTearDown(sourcesFocus.dispose);

  final router = GoRouter(
    initialLocation: '/online',
    routes: [
      GoRoute(
        path: '/online',
        builder: (_, _) => Scaffold(
          body: CloudPage(
            kind: kind ?? webdavKind,
            onSources: () => pushed.add('sources'),
            sourcesFocus: sourcesFocus,
          ),
        ),
        routes: [
          GoRoute(
            path: 'cloud/:kind/accounts/add',
            builder: (_, s) {
              pushed.add(s.uri.toString());
              return const Scaffold(body: Text('add-account-page'));
            },
          ),
          GoRoute(
            path: 'cloud/:kind/accounts/:uid',
            builder: (_, s) {
              pushed.add(s.uri.toString());
              return Scaffold(
                body: Text('edit-account-${s.pathParameters['uid']}'),
              );
            },
          ),
          GoRoute(
            path: 'cloud/:kind/accounts',
            builder: (_, s) {
              pushed.add(s.uri.toString());
              return const Scaffold(body: Text('accounts-list-page'));
            },
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: buildHilodyTheme(brightness: brightness),
        locale: const Locale('vi'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
          ),
          child: child!,
        ),
        routerConfig: router,
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  }
  return FolderCloudEnv(
    db: db,
    container: container,
    router: router,
    repo: repo,
    network: network,
    sync: sync,
    playback: playback,
    favorites: favorites,
    sourceIds: sourceIds,
    pushed: pushed,
  );
}
