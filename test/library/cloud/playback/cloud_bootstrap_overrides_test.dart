import 'dart:async';

import 'package:hilody/src/foundation/undo_break.dart';

import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/backup/state/backup_pending_provider.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/hilody_bootstrap.dart';
import 'package:hilody/src/fonts/data/font_registrar.dart';
import 'package:hilody/src/library/data/cloud/lyrics/cloud_lyrics_impl.dart';
import 'package:hilody/src/library/data/cloud/playback/cloud_account_sessions.dart';
import 'package:hilody/src/library/data/cloud/playback/cloud_remote_playback.dart';
import 'package:hilody/src/library/data/cloud/playback/cloud_track_bytes.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/cloud/cloud_login_vault_provider.dart';
import 'package:hilody/src/library/state/cloud/cloud_play_touch.dart';
import 'package:hilody/src/library/state/edit/track_edits_providers.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/media/domain/cloud_account_states.dart';
import 'package:hilody/src/online/data/edits/plugin_track_rebuilder.dart';
import 'package:hilody/src/online/ui/sheet/source_hold.dart';
import 'package:hilody/src/playback/state/cloud_account_resolver.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';
import 'package:hilody/src/shell/ui/playback_notice_listener.dart'
    as notice_listener;

import 'package:hilody_source_api/hilody_source_api.dart';

import '../../../database/support/test_db.dart';
import '../../../support/async_settle.dart';
import '../../../support/memory_settings_store.dart';
import '../../../support/test_app_paths.dart';

class _NoSessions extends Fake implements CloudAccountSessions {}

class _FakeNetworkCost implements NetworkCost {
  _FakeNetworkCost(this._current);
  NetworkCostLevel _current;
  final _changes = StreamController<NetworkCostLevel>.broadcast();

  bool get hasListener => _changes.hasListener;

  @override
  NetworkCostLevel get current => _current;

  @override
  Stream<NetworkCostLevel> get changes => _changes.stream;

  void update(NetworkCostLevel next) {
    _current = next;
    _changes.add(next);
  }

  @override
  Future<void> dispose() => _changes.close();
}

BootstrapResult _bootstrapResult(AppDatabase db, Directory dir) =>
    BootstrapResult(
      nativeVersions: 'test',
      paths: TestAppPaths.single(dir),
      settings: MemorySettingsStore(),
      deviceId: 'test-device',
      database: db,
      registry: ExtensionRegistry()..install(const [OnlineExtension()]),
    );

void main() {
  // The tests once per break, so that no break hides another: group `break 0`
  // is the control and must stay green.
  for (final number in const [0, 23]) {
    group('break $number:', () {
      setUp(() => undoBreak = number);
      tearDown(() => undoBreak = 0);
      _tests();
    });
  }
}

void _tests() {
  testWidgets(
    'buildHilodyRoot installs cloudAppOverrides and watches cloudPlayTouchBootstrapProvider without creating player',
    (tester) async {
      final db = openTestDb();
      addTearDown(() => tester.runAsync(db.close));
      final dir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('cloud-boot-'),
      );
      addTearDown(() => tester.runAsync(() => dir!.delete(recursive: true)));
      final cost = _FakeNetworkCost(NetworkCostLevel.unmetered);
      addTearDown(cost.dispose);

      var playerCreated = false;
      var bootstrapWatched = false;
      var cleanupWatched = false;
      var retryWatched = false;
      late WidgetRef capturedRef;

      await tester.pumpWidget(
        buildHilodyRoot(
          started: _bootstrapResult(db, dir!),
          fontRegistrar: FontRegistrar(),
          resolveWindowMode: () async => false,
          edgeToEdge: false,
          overrides: [
            networkCostProvider.overrideWithValue(cost),
            playerControllerProvider.overrideWith((_) {
              playerCreated = true;
              throw StateError('player must not be created during bootstrap');
            }),
            cloudPlayTouchBootstrapProvider.overrideWith((ref) {
              bootstrapWatched = true;
            }),
            cloudLoginCleanupProvider.overrideWith((ref) {
              cleanupWatched = true;
            }),
            backupRetryProvider.overrideWith((ref) {
              retryWatched = true;
            }),
          ],
          child: Consumer(
            builder: (_, ref, _) {
              capturedRef = ref;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      try {
        await tester.pump();

        expect(
          bootstrapWatched,
          isTrue,
          reason: 'root Consumer must watch cloudPlayTouchBootstrapProvider',
        );
        expect(cleanupWatched, isTrue);
        expect(
          retryWatched,
          isTrue,
          reason: 'root Consumer must watch backupRetryProvider',
        );
        expect(playerCreated, isFalse);
        expect(
          capturedRef.read(pluginTrackRebuilderProvider),
          isA<PluginTrackRebuilder>(),
        );
        expect(capturedRef.read(trackBytesProvider), isA<CloudTrackBytes>());
        expect(
          capturedRef.read(cloudRemotePlaybackProvider),
          isA<CloudRemotePlayback>(),
        );
        expect(capturedRef.read(cloudLyricsProvider), isA<CloudLyricsImpl>());
        expect(capturedRef.read(cloudSongRefreshProvider), isNotNull);
        expect(capturedRef.read(cloudAccountResolverProvider), isNotNull);
        expect(capturedRef.read(openCloudAccountProvider), isNotNull);
        expect(capturedRef.read(openCloudAccountReAddProvider), isNotNull);
        expect(capturedRef.read(onlineWebPageProvider), isNotNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(pumpEventQueue);
        await tester.pump(const Duration(milliseconds: 1));
      }
    },
  );

  testWidgets(
    'buildHilodyRoot default cloudPlayTouchBootstrapProvider stays lazy before player creation',
    (tester) async {
      final db = openTestDb();
      addTearDown(() => tester.runAsync(db.close));
      final dir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('cloud-boot-lazy-'),
      );
      addTearDown(() => tester.runAsync(() => dir!.delete(recursive: true)));
      final cost = _FakeNetworkCost(NetworkCostLevel.unmetered);
      addTearDown(cost.dispose);

      var playerCreated = false;
      await tester.pumpWidget(
        buildHilodyRoot(
          started: _bootstrapResult(db, dir!),
          fontRegistrar: FontRegistrar(),
          resolveWindowMode: () async => false,
          edgeToEdge: false,
          overrides: [
            networkCostProvider.overrideWithValue(cost),
            playerControllerProvider.overrideWith((_) {
              playerCreated = true;
              throw StateError('player must not be created during bootstrap');
            }),
          ],
          child: const SizedBox.shrink(),
        ),
      );
      try {
        await tester.pump();
        expect(playerCreated, isFalse);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(pumpEventQueue);
        await tester.pump(const Duration(milliseconds: 1));
      }
    },
  );

  testWidgets(
    'buildHilodyRoot resolves cloud account states and opens account edit/re-add routes',
    (tester) async {
      final db = openTestDb();
      addTearDown(() => tester.runAsync(db.close));
      final dir = await tester.runAsync(
        () => Directory.systemTemp.createTemp('cloud-boot-ui-'),
      );
      addTearDown(() => tester.runAsync(() => dir!.delete(recursive: true)));
      final cost = _FakeNetworkCost(NetworkCostLevel.unmetered);
      addTearDown(cost.dispose);

      await tester.runAsync(() async {
        final liveId = await db
            .into(db.sources)
            .insert(
              SourcesCompanion.insert(
                uid: 'src:sub/1',
                kind: SourceKind.subsonic,
                name: 'Home Subsonic',
                root: const Value('https://nav.example/'),
                account: const Value('alice'),
                addedAt: 1,
                updatedAt: 1,
              ),
            );
        await db
            .into(db.sourceMounts)
            .insert(
              SourceMountsCompanion.insert(
                sourceId: Value(liveId),
                root: const Value('https://nav.example/'),
                addedAt: 1,
              ),
            );
        final removedId = await db
            .into(db.sources)
            .insert(
              SourcesCompanion.insert(
                uid: 'src:dav-removed',
                kind: SourceKind.webdav,
                name: 'Old NAS',
                root: const Value('https://old.example/'),
                account: const Value('bob'),
                deletedAt: const Value(99),
                addedAt: 1,
                updatedAt: 1,
              ),
            );
        await db
            .into(db.sourceMounts)
            .insert(
              SourceMountsCompanion.insert(
                sourceId: Value(removedId),
                root: const Value('https://old.example/'),
                addedAt: 1,
              ),
            );
      });

      late BuildContext capturedContext;
      late WidgetRef capturedRef;
      CloudAccountState? resolvedLive;
      CloudAccountState? resolvedRemoved;
      const liveTrack = TrackInfo(
        id: TrackId(1),
        title: 'Live',
        status: TrackAvailability.remote,
        relPath: '',
        cloudSourceUid: 'src:sub/1',
        cloudSourceKind: SourceKind.subsonic,
      );
      const removedTrack = TrackInfo(
        id: TrackId(2),
        title: 'Removed',
        status: TrackAvailability.remote,
        relPath: '',
        cloudSourceUid: 'src:dav-removed',
        cloudSourceKind: SourceKind.webdav,
      );

      Object? lastExtra;
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Consumer(
              builder: (ctx, ref, _) {
                capturedContext = ctx;
                capturedRef = ref;
                final resolver = ref.watch(cloudAccountResolverProvider)!;
                resolvedLive = resolver(ref, liveTrack);
                resolvedRemoved = resolver(ref, removedTrack);
                return const Text('root');
              },
            ),
          ),
          GoRoute(path: '/online', builder: (_, _) => const Text('online')),
          GoRoute(
            path: '/online/cloud/:kind/accounts/add',
            builder: (_, state) {
              lastExtra = state.extra;
              return Text('add:${state.pathParameters['kind']}');
            },
          ),
          GoRoute(
            path: '/online/cloud/:kind/accounts/:uid',
            builder: (_, state) => Text(
              'edit:${state.pathParameters['kind']}:${state.pathParameters['uid']}',
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        buildHilodyRoot(
          started: _bootstrapResult(db, dir!),
          fontRegistrar: FontRegistrar(),
          resolveWindowMode: () async => false,
          edgeToEdge: false,
          overrides: [
            networkCostProvider.overrideWithValue(cost),
            cloudStatusProvider.overrideWith(
              (_, _) => Stream.value(const CloudSyncStatus(SyncPhase.idle)),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await pumpUntil(
        tester,
        () =>
            resolvedLive?.availability == CloudAvailability.available &&
            resolvedRemoved?.availability == CloudAvailability.removed,
        what: 'cloud account states loaded',
      );

      expect(resolvedLive?.uid, 'src:sub/1');
      expect(resolvedLive?.availability, CloudAvailability.available);
      expect(resolvedRemoved?.uid, 'src:dav-removed');
      expect(resolvedRemoved?.availability, CloudAvailability.removed);

      // Playback notice opener pushes account edit page with decoded uid.
      capturedRef.read(notice_listener.openCloudAccountProvider(router))(
        'subsonic',
        'src:sub/1',
      );
      await tester.pumpAndSettle();
      expect(find.text('edit:subsonic:src:sub/1'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();

      // Track block opener pushes account edit page.
      capturedRef.read(openCloudAccountProvider)!(
        capturedContext,
        'subsonic',
        'src:sub/1',
      );
      await tester.pumpAndSettle();
      expect(find.text('edit:subsonic:src:sub/1'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();

      // Track block re-add opener pushes add-account page with prefill extra.
      capturedRef.read(openCloudAccountReAddProvider)!(
        capturedContext,
        'src:dav-removed',
      );
      await pumpUntil(
        tester,
        () => find.text('add:webdav').evaluate().isNotEmpty,
        what: 'add-account route pushed',
      );
      expect(find.text('add:webdav'), findsOneWidget);
      final prefill = lastExtra as AccountPrefill?;
      expect(prefill?.kind, 'webdav');
      expect(prefill?.username, 'bob');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(pumpEventQueue);
      await tester.pump(const Duration(milliseconds: 1));
    },
  );

  test('cloudServicesOverride wires network cost to HostLimiter and disposes it', () async {
    final prevOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = prevOverrides);
    final activeRequests = <Completer<void>>[];
    final twoArrived = Completer<void>();
    final fourArrived = Completer<void>();

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      for (final c in activeRequests) {
        if (!c.isCompleted) c.complete();
      }
      await server.close(force: true);
    });
    server.listen((req) async {
      final gate = Completer<void>();
      activeRequests.add(gate);
      if (activeRequests.length == 2 && !twoArrived.isCompleted) {
        twoArrived.complete();
      }
      if (activeRequests.length == 4 && !fourArrived.isCompleted) {
        fourArrived.complete();
      }
      await gate.future;
      req.response.statusCode = 206;
      req.response.headers.set('content-range', 'bytes 0-3/4');
      req.response.headers.contentLength = 4;
      req.response.add(const [0, 1, 2, 3]);
      await req.response.close();
    });

    final cost = _FakeNetworkCost(NetworkCostLevel.metered);
    addTearDown(cost.dispose);
    final container = ProviderContainer(
      overrides: [
        networkCostProvider.overrideWithValue(cost),
        extensionRegistryProvider.overrideWithValue(
          ExtensionRegistry()..install(const [OnlineExtension()]),
        ),
        cloudServicesOverride(
          decode: (p, _) async => TagRead(path: p),
          saveCover: (_) async => 'cover-key',
        ),
      ],
    );
    addTearDown(container.dispose);

    final services = container.read(cloudServicesProvider);
    expect(cost.hasListener, isTrue);

    final address = (SourceAddress.parse(
      'http://127.0.0.1:${server.port}',
    ) as Ok<SourceAddress, Object>).value;
    final provider = services.connections.openCheck(
      'webdav',
      root: address.toString(),
      user: 'user',
      password: 'pw',
    );

    final cancel = CancelToken();
    addTearDown(cancel.cancel);
    final opens = List.generate(
      4,
      (i) => provider.openRange(
        'track-$i.mp3',
        start: 0,
        endInclusive: 3,
        priority: SourcePriority.scan,
        cancel: cancel,
      ),
    );

    // On a metered network only 2 scan requests reach the server concurrently.
    await twoArrived.future.timeout(const Duration(seconds: 2));
    await pumpEventQueue(times: 20);
    expect(activeRequests.length, 2);

    // Switching to unmetered opens the remaining 2 scan slots immediately.
    cost.update(NetworkCostLevel.unmetered);
    await fourArrived.future.timeout(const Duration(seconds: 2));
    expect(activeRequests.length, 4);

    for (final c in activeRequests) {
      c.complete();
    }
    final results = await Future.wait(opens);
    for (final r in results) {
      expect(r, isA<Ok<SourceStreamResponse, SourceError>>());
      final opened = (r as Ok<SourceStreamResponse, SourceError>).value;
      opened.close();
    }

    container.dispose();
    await until(
      () => !cost.hasListener,
      timeout: const Duration(seconds: 2),
      what: 'network cost listener removed',
    );
    expect(cost.hasListener, isFalse);
  });

  test('track bytes serve the registered source kinds only', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        extensionRegistryProvider.overrideWithValue(
          ExtensionRegistry()..install(const [OnlineExtension()]),
        ),
        cloudAccountSessionsProvider.overrideWithValue(_NoSessions()),
        cloudTrackBytesOverride,
      ],
    );
    addTearDown(container.dispose);
    final ids = {
      for (final kind in [SourceKind.webdav, SourceKind.plugin, 'unknown'])
        kind: await addTrack(
          db,
          await addSource(db, kind: kind, name: kind),
          locator: kind,
        ),
    };

    final supported = await container.read(trackBytesProvider).supported([
      ...ids.values,
    ]);

    expect(supported, {ids[SourceKind.webdav]});
  });
}
