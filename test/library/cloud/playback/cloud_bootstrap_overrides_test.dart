import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/cloud/lyrics/cloud_lyrics_impl.dart';
import 'package:hilody/src/library/data/cloud/playback/cloud_remote_playback.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/cloud/cloud_play_touch.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/media/domain/cloud_account_states.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/data/routed_remote_playback.dart';
import 'package:hilody/src/playback/state/cloud_account_resolver.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/shell/ui/playback_notice_listener.dart'
    as notice_listener;
import 'package:hilody/src/storage/domain/net/source_http_types.dart';
import 'package:hilody/src/storage/domain/net/source_priority.dart';

import '../../../database/support/test_db.dart';
import '../../../support/memory_settings_store.dart';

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

class _TestPaths implements AppPaths {
  _TestPaths(this.dir);
  final Directory dir;
  @override
  Directory get dataDir => dir;
  @override
  Directory get cacheDir => dir;
  @override
  Directory get configDir => dir;
}

void main() {
  test('cloudAppOverrides wires cloud playback, lyrics, refresh and lazy bootstrap', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final dir = await Directory.systemTemp.createTemp('cloud-boot-');
    addTearDown(() => dir.delete(recursive: true));
    final cost = _FakeNetworkCost(NetworkCostLevel.unmetered);
    addTearDown(cost.dispose);

    var playerCreated = false;
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appPathsProvider.overrideWithValue(_TestPaths(dir)),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        networkCostProvider.overrideWithValue(cost),
        cloudServicesOverride(
          decode: (p, _) async => TagRead(path: p),
          saveCover: (_) async => 'cover-key',
        ),
        playerControllerProvider.overrideWith((_) {
          playerCreated = true;
          throw StateError('player must not be created during bootstrap');
        }),
        ...cloudAppOverrides,
      ],
    );
    addTearDown(container.dispose);

    // Bootstrap listener watches playerCreatedProvider first and does not create player.
    container.read(cloudPlayTouchBootstrapProvider);
    expect(playerCreated, isFalse);

    expect(
      container.read(cloudRemotePlaybackProvider),
      isA<CloudRemotePlayback>(),
    );
    expect(container.read(cloudLyricsProvider), isA<CloudLyricsImpl>());
    expect(container.read(cloudSubsonicSongRefreshProvider), isNotNull);
    expect(container.read(cloudAccountResolverProvider), isNotNull);
    expect(container.read(openCloudAccountProvider), isNotNull);
    expect(container.read(openCloudAccountReAddProvider), isNotNull);
  });

  testWidgets(
    'cloudAppOverrides resolves cloud account states and opens account edit/re-add routes',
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

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          appPathsProvider.overrideWithValue(_TestPaths(dir!)),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          networkCostProvider.overrideWithValue(cost),
          cloudServicesOverride(
            decode: (p, _) async => TagRead(path: p),
            saveCover: (_) async => 'cover-key',
          ),
          cloudStatusProvider.overrideWith(
            (_, _) => Stream.value(const CloudSyncStatus(SyncPhase.idle)),
          ),
          ...cloudAppOverrides,
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();

      expect(resolvedLive?.uid, 'src:sub/1');
      expect(resolvedLive?.availability, CloudAvailability.available);
      expect(resolvedRemoved?.uid, 'src:dav-removed');
      expect(resolvedRemoved?.availability, CloudAvailability.removed);

      // Playback notice opener pushes account edit page with decoded uid.
      container.read(notice_listener.openCloudAccountProvider(router))(
        'subsonic',
        'src:sub/1',
      );
      await tester.pumpAndSettle();
      expect(find.text('edit:subsonic:src:sub/1'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();

      // Track block opener pushes account edit page.
      container.read(openCloudAccountProvider)!(
        capturedContext,
        'subsonic',
        'src:sub/1',
      );
      await tester.pumpAndSettle();
      expect(find.text('edit:subsonic:src:sub/1'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();

      // Track block re-add opener pushes add-account page with prefill extra.
      await tester.runAsync(() async {
        container.read(openCloudAccountReAddProvider)!(
          capturedContext,
          'src:dav-removed',
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('add:webdav'), findsOneWidget);
      final prefill = lastExtra as AccountPrefill?;
      expect(prefill?.kind, 'webdav');
      expect(prefill?.username, 'bob');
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
    final provider = services.factory(
      'webdav',
      address,
      'user',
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
    await Future<void>.delayed(const Duration(milliseconds: 80));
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
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(cost.hasListener, isFalse);
  });
}
