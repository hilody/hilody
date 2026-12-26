import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/hilody_bootstrap.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/fonts/data/font_registrar.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/library_extension.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/scan/album_grouping_settings.dart';
import 'package:hilody/src/library/state/scan/read_rules_settings.dart';
import 'package:hilody/src/library/ui/menus/more_button.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/online/ui/cloud/cloud_routes.dart';
import 'package:hilody/src/online/ui/online_root/online_root_header.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/cover_providers.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../database/support/test_db.dart';
import '../../support/async_settle.dart';
import '../../support/fake_cloud_source.dart';
import '../../support/memory_settings_store.dart';
import '../../support/test_app_paths.dart';

class _License implements LicenseService {
  var status = LicenseStatus.granted;
  final controller = StreamController<void>.broadcast(sync: true);
  @override
  LicenseStatus statusOf(ProFeature feature) => status;
  @override
  Stream<void> get changes => controller.stream;

  void set(LicenseStatus value) {
    status = value;
    controller.add(null);
  }
}

class _Unmetered implements NetworkCost {
  @override
  NetworkCostLevel get current => NetworkCostLevel.unmetered;
  @override
  Stream<NetworkCostLevel> get changes => const Stream.empty();
  @override
  Future<void> dispose() async {}
}

const _cover = 'aa/0123456789abcdef0123456789abcdef';

/// Starts like a FLAC file: the proxy sniffs the format before it serves.
const _song = [0x66, 0x4c, 0x61, 0x43, 0, 0, 0, 0x22, 1, 2, 3, 4];
final _uid = sourceUidForRemote('fake-cloud', 'fake-77', '');

FakeCloudServer _libraryServer() {
  final song = CloudSongItem(
    accountUid: _uid,
    locator: 's1',
    relPath: '',
    revision: 'r1',
    serverTags: const CloudSongTags(
      title: 'Fake song',
      album: 'Fake album',
      artists: ['A'],
      durationMs: 1000,
      coverRef: 'c1',
    ),
  );
  return FakeCloudServer()
    ..files['s1'] = _song
    ..songs['s1'] = song
    ..lyrics['s1'] = 'made-up words'
    ..albums['a1'] = CloudAlbumDetail(
      album: CloudAlbumCard(accountUid: _uid, id: 'a1', title: 'Fake album'),
      songs: [song],
    );
}

AppDatabase _openDb() => AppDatabase(
  DatabaseConnection(
    NativeDatabase.memory(setup: configureConnection),
    closeStreamsSynchronously: true,
  ),
);

/// Real work (files, sockets, the database) and animations, until [done].
Future<void> _wait(WidgetTester t, bool Function() done, String what) =>
    pumpUntil(
      t,
      done,
      step: const Duration(milliseconds: 50),
      maxFake: const Duration(minutes: 2),
      timeout: const Duration(seconds: 30),
      what: what,
    );

Future<void> _see(WidgetTester t, Finder finder) async {
  await _wait(t, () => finder.evaluate().isNotEmpty, '$finder');
  // The end of a page or sheet transition.
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tap(WidgetTester t, Finder finder) async {
  await _see(t, finder);
  await t.tap(finder);
  await t.pump();
}

/// Awaits work that needs the real event loop.
Future<T> _real<T>(WidgetTester t, Future<T> Function() work) async =>
    (await t.runAsync(work)) as T;

class _App {
  _App(this.t, this.db, this.router);
  final WidgetTester t;
  final AppDatabase db;
  final GoRouter router;
  late WidgetRef ref;

  Future<List<Map<String, Object?>>> rows(String sql) => _real(
    t,
    () async => [for (final r in await db.customSelect(sql).get()) r.data],
  );

  Future<Playable> resolve(int id) => _real(
    t,
    () async => (await ref.read(playableResolverProvider).resolve([
      TrackId(id),
    ]))[TrackId(id)]!,
  );

  /// What the player does with a stream: open it, then read it.
  Future<List<int>> bytes(Uri uri) => _real(t, () async {
    final options = await ref
        .read(remotePlaybackProvider)
        .openOptionsFor(uri, abandoned: Completer<void>().future);
    expect(options, isNotNull);
    final client = HttpClient();
    try {
      final response = await (await client.getUrl(uri)).close();
      if (response.statusCode >= 300) return [-response.statusCode];
      return await response.fold<List<int>>(
        [],
        (all, part) => all..addAll(part),
      );
    } finally {
      client.close(force: true);
    }
  });

  Future<void> close() async {
    await t.pumpWidget(const SizedBox.shrink());
    await t.runAsync(pumpEventQueue);
    await t.pump(const Duration(seconds: 1));
  }
}

/// The app over the built-in Online pages and [entry].
Future<_App> _start(
  WidgetTester t, {
  required FakeCloudServer server,
  CloudSourceEntry? entry,
  LicenseService? license,
  Future<void> Function(AppDatabase db)? seed,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(420, 1200);
  addTearDown(t.view.reset);
  final previous = HttpOverrides.current;
  HttpOverrides.global = null;
  addTearDown(() => HttpOverrides.global = previous);
  final db = _openDb();
  addTearDown(() => t.runAsync(db.close));
  final dir = await _real(
    t,
    () => Directory.systemTemp.createTemp('fake-journey-'),
  );
  addTearDown(() => t.runAsync(() => dir.delete(recursive: true)));
  if (seed != null) await t.runAsync(() => seed(db));
  final registry = ExtensionRegistry()..install(const [OnlineExtension()]);
  if (entry != null) registry.addCloudSource(entry);
  if (license != null) registry.setLicenseService(license);
  final router = GoRouter(initialLocation: '/online', routes: registry.routes);
  addTearDown(router.dispose);
  final app = _App(t, db, router);
  await t.pumpWidget(
    buildHilodyRoot(
      started: BootstrapResult(
        nativeVersions: 'test',
        paths: TestAppPaths.single(dir),
        settings: MemorySettingsStore()..write('app.language', 'vi'),
        deviceId: 'test-device',
        database: db,
        registry: registry,
      ),
      fontRegistrar: FontRegistrar(),
      resolveWindowMode: () async => false,
      edgeToEdge: false,
      overrides: [
        networkCostProvider.overrideWithValue(_Unmetered()),
        cloudCoverMissDebounceProvider.overrideWithValue(Duration.zero),
      ],
      child: Consumer(
        builder: (_, ref, _) {
          app.ref = ref;
          return MaterialApp.router(
            routerConfig: router,
            theme: buildHilodyTheme(brightness: Brightness.light),
            locale: const Locale('vi'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (_, child) => Scaffold(body: child),
          );
        },
      ),
    ),
  );
  return app;
}

/// Online → sources → the cloud chip → [row].
Future<void> _pickInSheet(WidgetTester t, Finder row) async {
  await _tap(t, find.byType(OnlineSourcesButton));
  await _tap(t, find.text('Đám mây'));
  await _tap(t, row);
}

Future<void> _signIn(WidgetTester t, String code) async {
  await _see(t, find.byKey(const ValueKey('fake-code')));
  await t.enterText(find.byKey(const ValueKey('fake-code')), code);
  await _tap(t, find.text('Save fake'));
}

/// Adds the library account through the pages and saves its song.
Future<void> _addAndSave(_App app) async {
  final t = app.t;
  await _pickInSheet(t, find.byKey(const ValueKey('cloud-kind-fake-cloud')));
  await _see(t, find.text('No account'));
  await _tap(t, find.text('Thêm tài khoản'));
  await _signIn(t, 'nope');
  await _see(t, find.text('authFailed'));
  expect(await app.rows('SELECT id FROM sources'), isEmpty);
  await _signIn(t, 'code-1');
  await _tap(t, find.text('Fake album'));
  await _see(t, find.text('Fake song'));
  await _tap(
    t,
    find.descendant(
      of: find.widgetWithText(KMediaCard, 'Fake song'),
      matching: find.byType(LibraryMoreButton),
    ),
  );
  await _tap(t, find.text('Thêm vào thư viện'));
  await _see(t, find.textContaining('Đã thêm'));
}

/// Account sheet → manage accounts → the account → delete → confirm. A locked
/// page has no account sheet: its own button manages the accounts.
Future<void> _removeThroughPages(_App app, {bool locked = false}) async {
  final t = app.t;
  app.router.go('/online');
  // A toast at the bottom would take the tap meant for the sheet.
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(seconds: 1));
  }
  if (!locked) await _tap(t, find.byIcon(KIcons.personSettings));
  await _tap(t, find.text('Quản lý tài khoản (1)'));
  await _see(t, find.text('Home'));
  await _tap(t, find.text('Home').last);
  await _tap(t, find.text('Delete fake'));
  await _tap(
    t,
    find.descendant(
      of: find.byType(KDestructiveButton),
      matching: find.text('Xoá tài khoản'),
    ),
  );
  var left = true;
  await _wait(t, () {
    unawaited(
      app.db
          .customSelect('SELECT deleted_at FROM sources')
          .getSingle()
          .then((r) => left = r.data['deleted_at'] == null),
    );
    return !left;
  }, 'the account is removed');
  final rows = await app.rows('SELECT config_json FROM sources');
  expect(rows.single['config_json'], isNot(contains('auth')));
}

void main() {
  testWidgets('a library source, from adding it to removing it', (t) async {
    final server = _libraryServer();
    final app = await _start(t, server: server, entry: fakeCloudEntry(server));
    try {
      await _addAndSave(app);

      final track = (await app.rows('SELECT id,in_library FROM tracks')).single;
      expect(track['in_library'], 1);
      final playable = await app.resolve(track['id']! as int);
      expect(playable, isA<RemoteStream>());
      expect(await app.bytes((playable as RemoteStream).uri), _song);
      final lyrics = await _real(
        t,
        () => app.ref
            .read(cloudLyricsProvider)
            .fetch(_uid, 's1', cancel: CancelToken()),
      );
      expect(lyrics?.text, contains('made-up words'));

      await _removeThroughPages(app);
    } finally {
      await app.close();
    }
  });

  testWidgets('the same source when Pro ends', (t) async {
    final server = _libraryServer();
    final license = _License();
    addTearDown(license.controller.close);
    final app = await _start(
      t,
      server: server,
      entry: fakeCloudEntry(server, requiredFeature: const ProFeature('pro')),
      license: license,
    );
    try {
      await _addAndSave(app);
      final id = (await app.rows('SELECT id FROM tracks')).single['id']! as int;
      expect(await app.resolve(id), isA<RemoteStream>());
      await t.runAsync(
        () => app.db.customStatement("UPDATE tracks SET cover_key='$_cover'"),
      );
      final phases = <SyncPhase>{};
      final watch = app.ref
          .read(cloudSyncProvider)
          .watch(_uid)
          .listen((s) => phases.add(s.phase));
      addTearDown(watch.cancel);
      final sources = await app.rows('SELECT * FROM sources');
      final tracks = await app.rows('SELECT * FROM tracks');

      license.set(LicenseStatus.locked);
      await t.pump();
      final opened = server.opened;
      final coverAsks = server.coverAsks;
      final requests = server.requests.length;
      final locked = await app.resolve(id);
      expect((locked as Unplayable).reason, UnplayableReason.sourceLocked);
      app.ref.read(coverMissesProvider).report(_cover);
      for (var i = 0; i < 20; i++) {
        await t.runAsync(pumpEventQueue);
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(server.coverAsks, coverAsks);
      expect(server.opened, opened);
      expect(phases, isNot(contains(SyncPhase.needsLogin)));
      expect(await app.rows('SELECT * FROM sources'), sources);
      expect(await app.rows('SELECT * FROM tracks'), tracks);

      license.set(LicenseStatus.granted);
      await t.pump();
      final again = await app.resolve(id);
      expect(await app.bytes((again as RemoteStream).uri), _song);
      expect(server.requests.skip(requests).map((r) => r.password), [
        for (final _ in server.requests.skip(requests)) null,
      ]);

      license.set(LicenseStatus.locked);
      await t.pump();
      await _removeThroughPages(app, locked: true);
    } finally {
      await app.close();
    }
  });

  testWidgets('accounts without a source are removed from the sheet', (
    t,
  ) async {
    final server = FakeCloudServer();
    final app = await _start(
      t,
      server: server,
      seed: (db) async {
        for (final (kind, name, root, added) in [
          ('telegram', 'Chats', '', 2000),
          ('discord', 'Server', 'not a url', 1000),
        ]) {
          final id = await addSource(
            db,
            kind: kind,
            name: name,
            root: root,
            now: added,
          );
          await addMount(db, id, root: '/$kind');
          await addTrack(db, id, locator: '$kind.mp3');
          await db.customStatement(
            'UPDATE sources SET config_json=? WHERE id=?',
            ['{"auth":{"token":"made-up"}}', id],
          );
        }
      },
    );
    try {
      await _pickInSheet(t, find.text('Tài khoản không hỗ trợ'));
      for (final name in ['Chats', 'Server']) {
        await _tap(t, find.text(name));
        await _tap(t, find.widgetWithText(SetupRowFrame, 'Xoá tài khoản'));
        await _tap(
          t,
          find.descendant(
            of: find.byType(KDestructiveButton),
            matching: find.text('Xoá tài khoản'),
          ),
        );
        await _wait(
          t,
          () => find.textContaining('Đã xoá “$name”').evaluate().isNotEmpty,
          'the toast of $name',
        );
      }
      await _wait(
        t,
        () => app.router.state.uri.path == '/online',
        'back on Online',
      );
      final rows = await app.rows('SELECT config_json FROM sources');
      for (final row in rows) {
        expect(row['config_json'], isNot(contains('auth')));
      }
      expect(await app.rows('SELECT id FROM tracks'), hasLength(2));
    } finally {
      await app.close();
    }
  });

  // Not buildHilodyRoot: its tag reader is native, and it takes one override.
  testWidgets('a folder source is added, scanned and rescanned', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(420, 1200);
    addTearDown(t.view.reset);
    final server = FakeCloudServer()
      ..files['chat/1/one.mp3'] = utf8.encode('One')
      ..files['chat/2/two.mp3'] = utf8.encode('Two!')
      ..files['chat/3/three.mp3'] = utf8.encode('Three');
    final registry = ExtensionRegistry()
      ..install(const [LibraryExtension(), OnlineExtension()])
      ..addCloudSource(fakeFolderEntry(server));
    final db = _openDb();
    addTearDown(() => t.runAsync(db.close));
    final dir = await _real(
      t,
      () => Directory.systemTemp.createTemp('fake-folder-'),
    );
    addTearDown(() => t.runAsync(() => dir.delete(recursive: true)));
    final limiter = HostLimiter();
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        settingsStoreProvider.overrideWithValue(
          MemorySettingsStore()
            ..write('app.language', 'vi')
            ..write('online.cloudKind', 'fake-folder'),
        ),
        extensionRegistryProvider.overrideWithValue(registry),
        networkCostProvider.overrideWithValue(_Unmetered()),
        cloudServicesOverride(
          limiter: limiter,
          metered: () => false,
          decode: (path, bytes) async => TagRead(
            path: path,
            fields: TagFields(title: utf8.decode(bytes), artists: ['A']),
          ),
          saveCover: (_) async => 'cover',
        ),
        appPathsProvider.overrideWithValue(TestAppPaths.single(dir)),
        currentReadRulesProvider.overrideWithValue(LibraryReadRules.defaults),
        albumGroupingRunnerProvider.overrideWithValue(
          AlbumGroupingRunner(db: db, grouping: AlbumGrouping.new),
        ),
      ],
    );
    addTearDown(() async {
      await t.runAsync(limiter.dispose);
    });
    addTearDown(container.dispose);
    final router = GoRouter(
      initialLocation: '/online',
      routes: [
        GoRoute(
          path: '/online',
          builder: registry.routes
              .whereType<GoRoute>()
              .firstWhere((r) => r.path == '/online')
              .builder,
          routes: cloudRoutes(registry),
        ),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          theme: buildHilodyTheme(brightness: Brightness.light),
          locale: const Locale('vi'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (_, child) => Scaffold(body: child),
        ),
      ),
    );
    await _tap(t, find.text('Thêm tài khoản'));
    await _signIn(t, 'code-1');
    await _see(t, find.text('chat'));
    await _tap(t, find.byType(LibraryMoreButton));
    await _tap(t, find.text('Thêm vào thư viện'));

    Future<Map<String, Map<String, Object?>>> tracks() async => {
      for (final row in await _real(
        t,
        () async => [
          for (final r
              in await db
                  .customSelect('SELECT id,locator,title,status FROM tracks')
                  .get())
            r.data,
        ],
      ))
        row['locator']! as String: row,
    };
    final sync = container.read(cloudSyncProvider);
    await t.runAsync(() => Future<void>.delayed(Duration.zero));
    await pumpFuture(t, sync.whenIdle());
    var first = await tracks();
    for (var i = 0; i < 200 && first.length < 3; i++) {
      await t.runAsync(pumpEventQueue);
      await t.pump(const Duration(milliseconds: 50));
      first = await tracks();
    }
    await pumpFuture(t, sync.whenIdle());
    first = await tracks();
    expect(
      {for (final e in first.entries) e.key: e.value['title']},
      {
        'chat/1/one.mp3': 'One',
        'chat/2/two.mp3': 'Two!',
        'chat/3/three.mp3': 'Three',
      },
    );
    final renamed = first['chat/1/one.mp3']!['id'];
    await t.runAsync(() async {
      await db.customStatement(
        'INSERT INTO playlists(uid,name,kind,created_at,updated_at) '
        "VALUES('p','p',NULL,1,1)",
      );
      await db.customStatement(
        'INSERT INTO playlist_entries'
        '(uid,playlist_id,track_id,sort_key,added_at,updated_at) '
        "SELECT 'e',id,?,'a0',2,2 FROM playlists",
        [renamed],
      );
    });

    server.files['chat/1/uno.mp3'] = server.files.remove('chat/1/one.mp3')!;
    server.files.remove('chat/2/two.mp3');
    final uid = container.read(cloudAccountsProvider).value!.single.uid;
    await pumpFuture(t, sync.fullRescan(uid));
    final second = await tracks();
    expect(second['chat/1/uno.mp3']?['id'], renamed);
    expect(second['chat/2/two.mp3']?['status'], 'missing');
    expect(second['chat/3/three.mp3'], first['chat/3/three.mp3']);
    final entry = await _real(
      t,
      () async =>
          (await db
                  .customSelect('SELECT track_id FROM playlist_entries')
                  .getSingle())
              .data,
    );
    expect(entry['track_id'], renamed);

    await t.pumpWidget(const SizedBox.shrink());
    // Its schedule timer must be gone before the test ends.
    container.dispose();
    await t.runAsync(pumpEventQueue);
    await t.pump(const Duration(seconds: 1));
  });
}
