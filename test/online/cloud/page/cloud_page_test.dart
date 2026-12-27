import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/tables.dart' show PluginRow;
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/extension/state/registry_entries.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_search_controller.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_prefs_provider.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/cloud/cloud_sync_controller.dart';
import 'package:hilody/src/online/ui/cloud/page/cloud_page.dart';
import 'package:hilody/src/online/ui/online_root/online_source_root.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/streaming_slot_preference.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/browse_lookup.dart';
import '../../../support/cloud_kinds.dart';
import '../../../support/cloud_lock.dart';
import '../../../support/fake_cloud_source.dart';
import '../../../support/icon_button_finders.dart';
import '../../../support/memory_settings_store.dart';

CloudAccountView _account(
  String uid,
  String kind,
  String name, {
  String url = 'http://192.168.1.10:4533',
}) => (
  uid: uid,
  kind: kind,
  name: name,
  account: 'user',
  root: url,
  addedAt: 1000,
  lastScanAt: null,
);

class _FakePluginRows extends Fake implements PluginRows {}

class _StubLibraryBrowse implements LibraryCloudBrowse {
  _StubLibraryBrowse([this.newestError]);
  final SourceError? newestError;

  @override
  Future<Result<BrowsePage<CloudAlbumCard>, SourceError>> newest({
    String? pageToken,
    required CancelToken cancel,
  }) async => switch (newestError) {
    final error? => Err(error),
    null => const Ok(BrowsePage(items: [])),
  };

  @override
  Future<Result<BrowsePage<CloudAlbumCard>, SourceError>> albums({
    String? pageToken,
    required CancelToken cancel,
  }) async => const Ok(BrowsePage(items: []));

  @override
  Future<Result<BrowsePage<CloudArtistCard>, SourceError>> artists({
    String? pageToken,
    required CancelToken cancel,
  }) async => const Ok(BrowsePage(items: []));

  @override
  Future<Result<BrowsePage<CloudPlaylistCard>, SourceError>> playlists({
    String? pageToken,
    required CancelToken cancel,
  }) async => const Ok(BrowsePage(items: []));

  @override
  Future<Result<CloudAlbumDetail, SourceError>> album(
    String id, {
    required CancelToken cancel,
  }) async => const Err(SourceError(SourceErrorKind.notFound));

  @override
  Future<Result<CloudArtistDetail, SourceError>> artist(
    String id, {
    required CancelToken cancel,
  }) async => const Err(SourceError(SourceErrorKind.notFound));

  @override
  Future<Result<CloudPlaylistDetail, SourceError>> playlist(
    String id, {
    required CancelToken cancel,
  }) async => const Err(SourceError(SourceErrorKind.notFound));

  @override
  Future<Result<CloudLibrarySearchResult, SourceError>> search(
    String query, {
    String? pageToken,
    required CancelToken cancel,
  }) async => const Ok(
    CloudLibrarySearchResult(
      songs: BrowsePage(items: []),
      albums: BrowsePage(items: []),
      artists: BrowsePage(items: []),
    ),
  );

  @override
  Future<Result<Uint8List?, SourceError>> cover(
    String coverRef, {
    int? size,
    required CancelToken cancel,
  }) async => const Ok(null);
}

class _FakeNetworkCost implements NetworkCost {
  _FakeNetworkCost(this._current);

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

class _FakeSync extends Fake implements CloudSyncController {
  _FakeSync([Map<String, CloudSyncStatus>? initial])
    : _statuses = Map.of(initial ?? const {});

  final Map<String, CloudSyncStatus> _statuses;
  final _controllers = <String, StreamController<CloudSyncStatus>>{};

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

  @override
  void reportReachable(String uid) {
    final current = status(uid);
    if (current.phase == SyncPhase.failed &&
        current.error?.kind != SourceErrorKind.offline) {
      setStatus(uid, const CloudSyncStatus(SyncPhase.idle));
    }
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

class _Env {
  _Env(this.container, this.router, this.accounts, this.network, this.sync);

  final ProviderContainer container;
  final GoRouter router;
  final StreamController<List<CloudAccountView>> accounts;
  final _FakeNetworkCost network;
  final _FakeSync sync;
  final pushed = <String>[];
}

Future<_Env> _pumpRoot(
  WidgetTester tester, {
  List<CloudAccountView> accounts = const [],
  Map<String, Object?> store = const {'online.cloudKind': 'subsonic'},
  NetworkCostLevel networkLevel = NetworkCostLevel.unmetered,
  Map<String, CloudSyncStatus> statuses = const {},
  double width = 412,
  double textScale = 1,
  Brightness brightness = Brightness.light,
  bool disableAnimations = false,
  List<Override> overrides = const [],
  ExtensionRegistry? registry,
  CloudBrowseLookup? lookup,
}) async {
  tester.view.physicalSize = Size(width, 840);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final settings = MemorySettingsStore();
  for (final e in store.entries) {
    await settings.write(e.key, e.value);
  }
  final accountsCtrl = StreamController<List<CloudAccountView>>.broadcast();
  final network = _FakeNetworkCost(networkLevel);
  final sync = _FakeSync(statuses);
  addTearDown(() async {
    await accountsCtrl.close();
    await network.dispose();
    await sync.close();
  });

  final container = ProviderContainer(
    overrides: [
      extensionRegistryProvider.overrideWithValue(
        registry ?? testCloudRegistry,
      ),
      settingsStoreProvider.overrideWithValue(settings),
      networkCostProvider.overrideWithValue(network),
      cloudSyncProvider.overrideWithValue(sync),
      cloudAccountsProvider.overrideWith((ref) async* {
        yield accounts;
        yield* accountsCtrl.stream;
      }),
      installedPluginsProvider.overrideWith(
        (ref) => Stream.value(const <PluginRow>[]),
      ),
      pluginRowsProvider.overrideWithValue(_FakePluginRows()),
      pluginActivityProvider.overrideWith((ref) => const Stream.empty()),
      pluginStreamingUnlockedProvider.overrideWithValue(false),
      cloudBrowseLookupProvider.overrideWithValue(
        lookup ?? browseLookup((uid, cancel) async => _StubLibraryBrowse()),
      ),
      cloudBrowseTouchProvider.overrideWithValue((uid) async {}),
      localLibraryCoverLookupProvider.overrideWithValue(
        (req, {cancel}) async => null,
      ),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);

  late final _Env env;
  final router = GoRouter(
    initialLocation: '/online',
    routes: [
      GoRoute(
        path: '/online',
        builder: (_, _) => const Scaffold(
          body: PageHeaderScope(
            trailing: [Text('shell-ai'), Text('shell-search')],
            rootTrailing: [Text('shell-settings')],
            child: OnlineSourceRoot(),
          ),
        ),
        routes: [
          GoRoute(
            path: 'cloud/:kind/accounts/add',
            builder: (_, s) {
              env.pushed.add(s.uri.toString());
              return const Scaffold(body: Text('add-account-page'));
            },
          ),
          GoRoute(
            path: 'cloud/:kind/accounts/:uid',
            builder: (_, s) {
              env.pushed.add(s.uri.toString());
              return Scaffold(
                body: Text('edit-account-${s.pathParameters['uid']}'),
              );
            },
          ),
          GoRoute(
            path: 'cloud/:kind/accounts',
            builder: (_, s) {
              env.pushed.add(s.uri.toString());
              return const Scaffold(body: Text('accounts-list-page'));
            },
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);

  env = _Env(container, router, accountsCtrl, network, sync);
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
  await tester.pumpAndSettle();
  return env;
}

/// A third source that shows folders and scans nothing.
class _FolderSource extends FakeCloudSource {
  _FolderSource() : super(FakeCloudServer());

  @override
  String get kind => 'fake-folder';

  @override
  CloudSourceTraits get traits => const CloudSourceTraits(
    browseView: CloudBrowseView.folder,
    savesCollections: false,
    scansIntoLibrary: false,
    hasFileNames: true,
    refreshesSongs: false,
    loginInKeyring: false,
    songsDirectlyInFolder: false,
  );
}

void main() {
  testWidgets('a stored kind without a source shows no cloud page', (
    tester,
  ) async {
    await _pumpRoot(tester, store: const {'online.cloudKind': 'telegram'});
    expect(tester.takeException(), isNull);
    expect(find.byType(CloudPage), findsNothing);
  });

  testWidgets('a source that shows folders without scanning gets folders', (
    tester,
  ) async {
    final registry = ExtensionRegistry()
      ..addCloudSource(
        CloudSourceEntry(
          source: _FolderSource(),
          name: (_) => 'Folders',
          shortName: (_) => 'Folders',
          icon: KIcons.placeholder,
          hint: (_) => '',
          emptyText: (_) => 'No folder account',
          accountPage: (_, {uid, prefill, setupPath}) =>
              const SizedBox.shrink(),
        ),
      );
    final env = await _pumpRoot(
      tester,
      registry: registry,
      store: const {'online.cloudKind': 'fake-folder'},
    );
    expect(find.text('No folder account'), findsOneWidget);
    expect(
      env.container.read(cloudFolderSearchProvider('fake-folder').exists),
      isTrue,
    );
    expect(
      env.container.read(cloudLibrarySearchProvider('fake-folder').exists),
      isFalse,
    );
  });

  testWidgets('a source that shows a library gets the library', (tester) async {
    final env = await _pumpRoot(
      tester,
      registry: ExtensionRegistry()
        ..addCloudSource(fakeCloudEntry(FakeCloudServer())),
      store: const {'online.cloudKind': 'fake-cloud'},
    );
    expect(find.text('No account'), findsOneWidget);
    expect(
      env.container.read(cloudLibrarySearchProvider('fake-cloud').exists),
      isTrue,
    );
    expect(
      env.container.read(cloudFolderSearchProvider('fake-cloud').exists),
      isFalse,
    );
  });

  testWidgets(
    'OnlineSourceRoot renders CloudPage even with zero streaming plugins; no shell actions or header search',
    (tester) async {
      await _pumpRoot(
        tester,
        accounts: [_account('sub-1', 'subsonic', 'Navidrome Home')],
      );
      expect(find.byType(CloudPage), findsOneWidget);
      expect(find.text('Subsonic'), findsOneWidget);
      expect(find.text('shell-ai'), findsNothing);
      expect(find.text('shell-search'), findsNothing);
      expect(find.text('shell-settings'), findsNothing);
      expect(byIconButton('Nguồn: Subsonic / Navidrome'), findsOneWidget);
      // Search hint names the viewed account; title stays single-line kind only.
      expect(find.text('Tìm trên Navidrome Home'), findsOneWidget);
      expect(
        byIconButton(
          'Tài khoản Subsonic: đang xem Navidrome Home. Đổi tài khoản',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('desktop shell hides shell search and keeps single-line header', (
    tester,
  ) async {
    await _pumpRoot(
      tester,
      width: 1300,
      accounts: [_account('sub-1', 'subsonic', 'Navidrome Home')],
    );
    expect(find.text('Subsonic'), findsOneWidget);
    expect(find.text('shell-search'), findsNothing);
    expect(byIconButton('Nguồn: Subsonic / Navidrome'), findsOneWidget);
  });

  testWidgets(
    'no accounts shows empty state without search field or account button, Add navigates',
    (tester) async {
      final env = await _pumpRoot(tester, accounts: const []);
      expect(find.text('Chưa có tài khoản Subsonic.'), findsOneWidget);
      expect(
        find.textContaining('Kết nối server Navidrome, Gonic, Airsonic'),
        findsOneWidget,
      );
      expect(find.byType(KFilterField), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) => w is KIconButton && w.icon == KIcons.personSettings,
        ),
        findsNothing,
      );

      await tester.tap(find.text('Thêm tài khoản'));
      await tester.pumpAndSettle();
      expect(env.pushed, ['/online/cloud/subsonic/accounts/add']);
      expect(find.text('add-account-page'), findsOneWidget);
    },
  );

  testWidgets(
    'offline dims search field and shows offline empty state with retry',
    (tester) async {
      final env = await _pumpRoot(
        tester,
        accounts: [_account('sub-1', 'subsonic', 'Navidrome Home')],
        networkLevel: NetworkCostLevel.offline,
      );
      expect(find.text('Không có mạng.'), findsOneWidget);
      expect(
        find.text('Đám mây cần mạng. Nhạc trong máy vẫn nghe được ở Thư viện.'),
        findsOneWidget,
      );
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);

      env.network.setLevel(NetworkCostLevel.unmetered);
      await tester.pumpAndSettle();
      expect(find.text('Không có mạng.'), findsNothing);
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
    },
  );

  testWidgets(
    'needsLogin shows sign-in failure state and opens edit account page',
    (tester) async {
      final env = await _pumpRoot(
        tester,
        accounts: [_account('sub-1', 'subsonic', 'Navidrome Home')],
        statuses: const {'sub-1': CloudSyncStatus(SyncPhase.needsLogin)},
      );
      expect(find.text('Navidrome Home cần đăng nhập lại.'), findsOneWidget);
      expect(
        find.text(
          'Server từ chối mật khẩu đã lưu (có thể bạn vừa đổi mật khẩu).',
        ),
        findsOneWidget,
      );
      // Search bar & account button remain visible so user can switch accounts.
      expect(find.byType(KFilterField), findsOneWidget);

      await tester.tap(find.text('Đăng nhập'));
      await tester.pumpAndSettle();
      expect(env.pushed, ['/online/cloud/subsonic/accounts/sub-1']);
      expect(find.text('edit-account-sub-1'), findsOneWidget);
    },
  );

  testWidgets('Esc clears the search, wherever focus is', (tester) async {
    await _pumpRoot(
      tester,
      accounts: [_account('sub-1', 'subsonic', 'Navidrome Home')],
    );
    await tester.enterText(find.byType(TextField), 'abba');
    await tester.pumpAndSettle();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
  });

  testWidgets('unreachable account shows retryable error body', (tester) async {
    await _pumpRoot(
      tester,
      accounts: [_account('sub-1', 'subsonic', 'Navidrome Home')],
      statuses: const {'sub-1': CloudSyncStatus(SyncPhase.failed)},
    );
    expect(find.text('Không kết nối được Navidrome Home.'), findsOneWidget);
    expect(
      find.text('Kiểm tra server đang chạy và máy này cùng mạng với nó.'),
      findsOneWidget,
    );
    expect(find.text('Thử lại'), findsOneWidget);
  });

  testWidgets('server busy shows plain notice without action button', (
    tester,
  ) async {
    await _pumpRoot(
      tester,
      accounts: [_account('sub-1', 'subsonic', 'Navidrome Home')],
      statuses: const {'sub-1': CloudSyncStatus(SyncPhase.rateLimited)},
    );
    expect(find.text('Navidrome Home đang bận'), findsOneWidget);
    expect(
      find.text(
        'Server đang quét thư viện của nó. Bài mới thêm trên server có thể chưa hiện.',
      ),
      findsOneWidget,
    );
    expect(find.text('Thử lại'), findsNothing);
  });

  testWidgets(
    'selecting a newly added account updates the viewed account and search hint',
    (tester) async {
      final initial = _account('sub-1', 'subsonic', 'Navidrome Home');
      final added = _account('sub-2', 'subsonic', 'Gonic Server');
      final env = await _pumpRoot(tester, accounts: [initial]);
      expect(find.text('Tìm trên Navidrome Home'), findsOneWidget);

      env.accounts.add([added, initial]);
      await env.container
          .read(cloudAccountPrefsProvider.notifier)
          .select(subsonicKind.name, 'sub-2');
      await tester.pumpAndSettle();

      expect(find.text('Tìm trên Gonic Server'), findsOneWidget);
      expect(env.container.read(streamingSlotPreferenceProvider), isEmpty);
    },
  );

  testWidgets('header kind icon opens source sheet and switches to WebDAV', (
    tester,
  ) async {
    await _pumpRoot(
      tester,
      accounts: [_account('sub-1', 'subsonic', 'Navidrome Home')],
    );
    final subsonicButton = tester.widget<KIconButton>(
      byIconButton('Nguồn: Subsonic / Navidrome'),
    );
    expect(subsonicButton.icon, KIcons.musicServer);

    await tester.tap(byIconButton('Nguồn: Subsonic / Navidrome'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('WebDAV'));
    await tester.pumpAndSettle();

    expect(find.text('WebDAV'), findsOneWidget);
    expect(find.text('Chưa có tài khoản WebDAV.'), findsOneWidget);
    final webdavButton = tester.widget<KIconButton>(
      byIconButton('Nguồn: WebDAV'),
    );
    expect(webdavButton.icon, webdavKind.icon);
  });

  testWidgets('200% text scale and dark theme do not overflow', (tester) async {
    await _pumpRoot(
      tester,
      width: 360,
      textScale: 2,
      brightness: Brightness.dark,
      disableAnimations: true,
      accounts: [
        _account(
          'sub-1',
          'subsonic',
          'Navidrome Living Room Media Server Raspberry Pi 5',
        ),
      ],
    );
    expect(tester.takeException(), isNull);
  });

  const closed = SourceError(
    SourceErrorKind.unreachable,
    loginStoreUnavailable: true,
  );
  const title = 'Không mở được kho khoá của máy';

  testWidgets('a failed account with a closed keyring says so', (tester) async {
    await _pumpRoot(
      tester,
      accounts: [_account('a', 'subsonic', 'Home')],
      statuses: const {'a': CloudSyncStatus(SyncPhase.failed, error: closed)},
    );
    expect(find.text(title), findsOneWidget);
    expect(find.text('Thử lại'), findsOneWidget);
  });

  testWidgets('a library that meets a closed keyring says so', (tester) async {
    await _pumpRoot(
      tester,
      accounts: [_account('a', 'subsonic', 'Home')],
      lookup: browseLookup((uid, cancel) async => _StubLibraryBrowse(closed)),
    );
    expect(find.text(title), findsOneWidget);
    expect(find.text('Thử lại'), findsOneWidget);
  });

  for (final width in [412.0, 1280.0]) {
    for (final (name, kept, lapsed, title, message) in [
      (
        'never had Pro',
        false,
        false,
        'WebDAV cần Hilody Pro.',
        'Có Pro thì bạn nghe được',
      ),
      (
        'signed out',
        true,
        false,
        'Subsonic cần Hilody Pro. Máy này đang không có Pro.',
        'Đăng nhập Hilody ở Cài đặt',
      ),
      (
        'not checked for too long',
        true,
        true,
        'Hilody chưa kiểm tra lại được Pro trong 30 ngày qua.',
        'không phải đăng nhập lại Subsonic. Bài đã giữ',
      ),
    ]) {
      testWidgets('the locked page says why: $name, width $width', (
        tester,
      ) async {
        final locked = ValueNotifier(true);
        addTearDown(locked.dispose);
        await _pumpRoot(
          tester,
          width: width,
          store: {'online.cloudKind': kept ? 'subsonic' : 'webdav'},
          accounts: [if (kept) _account('a', 'subsonic', 'Home')],
          overrides: [
            cloudLockOverride(locked),
            cloudSourceLapsedProvider.overrideWith((ref, kind) => lapsed),
          ],
        );
        expect(find.text(title), findsOneWidget);
        expect(find.textContaining(message), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final kept in [true, false]) {
    testWidgets('a lapsed source, account kept $kept, asks for no sign-in', (
      tester,
    ) async {
      final locked = ValueNotifier(true);
      addTearDown(locked.dispose);
      final base = testCloudRegistry.cloudSource('subsonic')!;
      await _pumpRoot(
        tester,
        accounts: [if (kept) _account('a', 'subsonic', 'Home')],
        registry: ExtensionRegistry()
          ..addCloudSource(
            CloudSourceEntry(
              source: base.source,
              name: base.name,
              shortName: base.shortName,
              icon: base.icon,
              hint: base.hint,
              emptyText: base.emptyText,
              accountPage: base.accountPage,
              lapsedText: (_) => 'Không phải dán lại mã.',
            ),
          ),
        overrides: [
          cloudLockOverride(locked),
          cloudSourceLapsedProvider.overrideWith((ref, kind) => true),
        ],
      );
      expect(find.textContaining('chưa kiểm tra lại được Pro'), findsOneWidget);
      expect(
        find.text(
          kept
              ? 'Không phải dán lại mã.'
              : 'Nối mạng rồi mở lại Hilody để dùng tiếp.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('ăng nhập'), findsNothing);
    });
  }

  testWidgets('a locked source without an account offers nothing to add', (
    tester,
  ) async {
    final locked = ValueNotifier(true);
    addTearDown(locked.dispose);
    await _pumpRoot(tester, overrides: [cloudLockOverride(locked)]);
    expect(find.textContaining('cần Hilody Pro.'), findsOneWidget);
    expect(find.textContaining('Có Pro thì bạn nghe được'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);

    locked.value = false;
    await tester.pumpAndSettle();
    expect(find.textContaining('cần Hilody Pro'), findsNothing);
    expect(find.byType(FilledButton), findsOneWidget);
  });

  testWidgets('Back under the locked view leaves the search as typed', (
    tester,
  ) async {
    final locked = ValueNotifier(false);
    addTearDown(locked.dispose);
    await _pumpRoot(
      tester,
      accounts: [_account('sub-1', 'subsonic', 'Navidrome')],
      overrides: [cloudLockOverride(locked)],
    );
    await tester.enterText(find.byType(TextField), 'halo');
    await tester.pumpAndSettle();

    locked.value = true;
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    locked.value = false;
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'halo',
    );
  });
}
