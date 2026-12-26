import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart' show CloudSourceEntry;
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/data/cloud/browse/account_browse_runner.dart';
import 'package:hilody/src/library/data/cloud/cloud_account_repository.dart';
import 'package:hilody/src/library/data/cloud/cloud_connections.dart';
import 'package:hilody/src/library/data/cloud/cloud_cover_ref_import.dart';
import 'package:hilody/src/library/data/cloud/cloud_song_refresh.dart';
import 'package:hilody/src/library/data/cloud/lyrics/cloud_lyrics_impl.dart';
import 'package:hilody/src/library/data/cloud/playback/cloud_account_sessions.dart';
import 'package:hilody/src/library/data/cloud/playback/cloud_remote_playback.dart';
import 'package:hilody/src/library/data/cloud/playback/cloud_track_bytes.dart';
import 'package:hilody/src/library/data/scan/native_cover_import.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/library_extension.dart';
import 'package:hilody/src/library/state/cloud/browse/browse_track_writer_provider.dart';
import 'package:hilody/src/library/state/cloud/browse/cloud_browse_lookup.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/cloud/cloud_play_touch.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/library/state/scan/album_grouping_settings.dart';
import 'package:hilody/src/library/state/scan/read_rules_settings.dart';
import 'package:hilody/src/online/ui/cloud/folder_cloud_picker_source.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/playback/domain/remote_origin.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/playback/domain/track_bytes.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/router/state/app_flush.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:hilody_source_api/testing.dart';

import '../../database/support/test_db.dart';
import '../../support/fake_cloud_source.dart';
import '../../support/memory_settings_store.dart';
import '../../support/test_app_paths.dart';

/// What every provider of [_Source] did. A closed one refuses every call and
/// breaks the streams it still has open.
class _Log {
  int opened = 0, closed = 0, running = 0, closedWhileRunning = 0;

  /// The next calls wait for this.
  Completer<void>? gate;
  final bodies = <StreamController<List<int>>>[];

  Future<void> waitForGate() async => gate?.future;
}

class _Source extends FakeCloudSource {
  _Source(super.server, this.log);
  final _Log log;

  @override
  StorageProvider open(CloudOpenRequest request) {
    log.opened++;
    return _Provider(super.open(request), log);
  }

  @override
  Object? browse(StorageProvider provider, String accountUid) {
    final p = provider as _Provider;
    Future<Result<BrowsePage<CloudAlbumCard>, SourceError>> page() => p.call(
      () async => Ok(
        BrowsePage(items: [for (final a in server.albums.values) a.album]),
      ),
    );
    return FakeCloudBrowse(
      onAlbums: (_, _) => page(),
      onCover: (ref, _, _) => p.call(() async => Ok(server.covers[ref])),
    );
  }
}

class _Provider
    implements StorageProvider, ClosableProvider, SongRefreshProvider {
  _Provider(this.inner, this.log);
  final StorageProvider inner;
  final _Log log;
  bool closed = false;
  final _mine = <StreamController<List<int>>>[];
  int _responses = 0;

  Future<Result<T, SourceError>> call<T>(
    Future<Result<T, SourceError>> Function() request,
  ) async {
    const refused = Err<Never, SourceError>(
      SourceError(SourceErrorKind.protocol),
    );
    if (closed) return refused;
    log.running++;
    try {
      await log.waitForGate();
      return closed ? refused : await request();
    } finally {
      log.running--;
    }
  }

  @override
  Future<Result<ConnectionResult, SourceError>> connect({
    required CancelToken cancel,
  }) => call(() => inner.connect(cancel: cancel));

  /// Its body is fed by the test through [_Log.bodies].
  @override
  Future<Result<SourceStreamResponse, SourceError>> openRange(
    String locator, {
    required int start,
    int? endInclusive,
    SourcePriority priority = SourcePriority.playback,
    required CancelToken cancel,
  }) => call(() async {
    final body = StreamController<List<int>>();
    _responses++;
    _mine.add(body);
    log.bodies.add(body);
    return Ok(
      SourceStreamResponse(
        status: 206,
        headers: {
          'content-range':
              'bytes $start-${endInclusive ?? _audio.length - 1}'
              '/${_audio.length}',
        },
        body: body.stream,
        close: () => _responses--,
      ),
    );
  });

  @override
  Future<Result<Uint8List?, SourceError>> fetchCover(
    String locator, {
    required CancelToken cancel,
  }) => call(() => inner.fetchCover(locator, cancel: cancel));

  @override
  Future<Result<String?, SourceError>> fetchLyrics(
    String locator, {
    required CancelToken cancel,
  }) => call(() => inner.fetchLyrics(locator, cancel: cancel));

  @override
  Future<Result<CloudFolderPage, SourceError>> browseFolders(
    String? folderId, {
    String? pageToken,
    required CancelToken cancel,
  }) => call(
    () => inner.browseFolders(folderId, pageToken: pageToken, cancel: cancel),
  );

  @override
  Future<Result<CloudSongItem, SourceError>> fetchSong(
    String locator, {
    required CancelToken cancel,
  }) => call(
    () => (inner as SongRefreshProvider).fetchSong(locator, cancel: cancel),
  );

  @override
  Future<void> close() async {
    log.closed++;
    closed = true;
    if (log.running > 0 || _responses > 0) log.closedWhileRunning++;
    for (final body in _mine) {
      if (body.isClosed || !body.hasListener) continue;
      log.closedWhileRunning++;
      body.addError(const SourceError(SourceErrorKind.cancelled));
      unawaited(body.close());
    }
  }
}

class _Importer implements CoverImporter {
  @override
  Future<CoverImportResult> import({
    required String path,
    required String outDir,
    Object? crop,
  }) async => const CoverImportResult.done(key: 'new-cover');
}

final _account = Source(
  id: 1,
  uid: 'uid',
  kind: 'fake-cloud',
  name: 'n',
  root: '',
  configJson: '{"auth":{"token":"t"}}',
  addedAt: 0,
  updatedAt: 0,
);

({CloudConnections connections, _Log log}) _connections() {
  final log = _Log();
  final source = _Source(FakeCloudServer(), log);
  final http = SourceHttpClient();
  addTearDown(http.close);
  return (
    connections: CloudConnections(
      http: http,
      sourceOf: (_) => source,
      blockOf: (_) => null,
    ),
    log: log,
  );
}

Matcher get _cancelled => throwsA(
  isA<SourceError>().having((e) => e.kind, 'kind', SourceErrorKind.cancelled),
);

/// The app's cloud wiring with one signed-in account of [_Source].
class _App {
  final server = FakeCloudServer();
  final log = _Log();
  final limiter = HostLimiter();
  final db = openTestDb();
  late final ProviderContainer container;
  late final String uid;
  final needsLogin = <String>{};

  static Future<_App> start() async {
    final app = _App();
    final dir = Directory.systemTemp.createTempSync('borrow-');
    app.container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        appDatabaseProvider.overrideWithValue(app.db),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        extensionRegistryProvider.overrideWithValue(
          ExtensionRegistry()
            ..install(const [LibraryExtension()])
            ..addCloudSource(
              CloudSourceEntry(
                source: _Source(app.server, app.log),
                name: fakeCloudEntry(app.server).name,
                shortName: fakeCloudEntry(app.server).shortName,
                icon: fakeCloudEntry(app.server).icon,
                hint: fakeCloudEntry(app.server).hint,
                emptyText: fakeCloudEntry(app.server).emptyText,
                accountPage: fakeCloudEntry(app.server).accountPage,
              ),
            ),
        ),
        cloudServicesOverride(
          limiter: app.limiter,
          metered: () => false,
          decode: (path, _) async => TagRead(path: path),
          saveCover: (_) async => 'cover',
        ),
        appPathsProvider.overrideWithValue(TestAppPaths.single(dir)),
        currentReadRulesProvider.overrideWithValue(LibraryReadRules.defaults),
        albumGroupingRunnerProvider.overrideWithValue(
          AlbumGroupingRunner(db: app.db, grouping: AlbumGrouping.new),
        ),
        cloudCoverRefImportProvider.overrideWithValue(
          CloudCoverRefImport(app.db, dir.path, importer: _Importer()),
        ),
      ],
    );
    addTearDown(() async {
      app.container.dispose();
      await pumpEventQueue();
      await app.limiter.dispose();
      await app.db.close();
      dir.deleteSync(recursive: true);
    });
    app.uid = ((await app.repo.add(
      'fake-cloud',
      '',
      null,
      'code-1',
      'Fake',
    )) as Added).uid;
    return app;
  }

  CloudAccountRepository get repo =>
      container.read(cloudAccountRepositoryProvider);

  CloudConnections get connections =>
      container.read(cloudServicesProvider).connections;

  Future<CloudAccountSessions> sessions() async {
    final sessions = CloudAccountSessions(
      db,
      connections,
      isNeedsLogin: needsLogin.contains,
      onAuthFailed: needsLogin.add,
    );
    addTearDown(sessions.close);
    await sessions.ready;
    return sessions;
  }

  Future<int> song(String locator) async {
    final source = (await repo.accounts.find(uid))!.source;
    return addTrack(
      db,
      source.id,
      locator: locator,
      title: locator,
      status: TrackStatus.remote,
    );
  }
}

/// Runs [body] under a [ProviderScope], where an unused provider is disposed
/// sooner than in a bare container.
Future<void> _inScope(WidgetTester tester, Future<void> Function(_App) body) =>
    tester.runAsync(() async {
      final app = await _App.start();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: app.container,
          child: const SizedBox(),
        ),
      );
      await body(app);
      await tester.pumpWidget(const SizedBox());
    });

/// An audio body the sniffer accepts.
/// FLAC with its one metadata block, so the first chunk already names it.
final _audio = <int>[
  ...'fLaC'.codeUnits,
  ...[0x80, 0, 0, 34],
  ...List.filled(34, 0),
  ...[0xff, 0xf8],
  ...List.filled(100000 - 44, 7),
];

void main() {
  group('connections', () {
    test('a given back provider is closed after its last borrower', () async {
      final (:connections, :log) = _connections();
      final provider = connections.openAccount(_account);
      final first = connections.borrow(provider);
      final second = connections.borrow(provider);
      var closed = false;
      unawaited(connections.giveBack(provider).then((_) => closed = true));
      unawaited(connections.giveBack(provider));
      expect(() => connections.borrow(provider), _cancelled);
      first();
      first();
      await pumpEventQueue();
      expect((log.closed, closed), (0, false));
      second();
      await pumpEventQueue();
      expect((log.closed, closed), (1, true));
      expect(() => connections.borrow(provider), _cancelled);
    });

    test('a body that throws still returns the provider', () async {
      final (:connections, :log) = _connections();
      final provider = connections.openAccount(_account);
      await expectLater(
        connections.use(provider, () async => throw StateError('x')),
        throwsStateError,
      );
      await connections.giveBack(provider);
      expect(log.closed, log.opened);
    });

    test('closeAll does not wait for ever for a borrower', () async {
      final (:connections, :log) = _connections();
      final provider = connections.openAccount(_account);
      connections.borrow(provider);
      await connections.closeAll(limit: const Duration(milliseconds: 20));
      expect(log.closed, 1);
    });

    for (final (name, timeout, stop) in <(String, Duration, bool)>[
      ('ends', const Duration(minutes: 1), false),
      ('is cancelled', const Duration(minutes: 1), true),
      ('times out', const Duration(milliseconds: 20), false),
    ]) {
      test(
        'a browse call that $name keeps the storage while it runs',
        () async {
          final (:connections, :log) = _connections();
          final provider = connections.openAccount(_account);
          final runner = AccountBrowseRunner(
            networkCost: () => NetworkCostLevel.unmetered,
            isNeedsLogin: (_) => false,
            reportAuthFailed: (_) {},
            timeout: timeout,
          )..setViewedAccount('uid');
          addTearDown(runner.dispose);
          Future<T> lookup<T>(
            String uid,
            CancelToken cancel,
            Future<T> Function(Object?) body,
          ) => connections.use(
            provider,
            () => body(connections.browse(provider)),
          );
          final gate = log.gate = Completer<void>();
          final cancel = CancelToken();
          final running = runner.run<Object?>('uid', (cancel) async {
            final adapter = await lendBrowseAdapter<LibraryCloudBrowse>(
              lookup,
              'uid',
              cancel,
            );
            return adapter!.albums(cancel: cancel);
          }, cancel: cancel);
          await until(() => log.running == 1);
          final closed = connections.giveBack(provider);
          if (stop) cancel.cancel();
          if (stop || name == 'times out') await running;
          await pumpEventQueue();
          expect(log.closed, 0);
          gate.complete();
          await running;
          await closed;
          expect((log.closed, log.closedWhileRunning), (1, 0));
        },
      );
    }
  });

  test('the app exit closes a provider that is still borrowed', () async {
    final app = await _App.start();
    final sessions = await app.sessions();
    final provider = sessions
        .providerFor(app.uid)
        .fold((p) => p, (_) => fail('no provider'));
    sessions.borrow(provider);
    await FlushCoordinator(flush: (_) async {}).flushForExit(app.container);
    expect(app.log.closed, app.log.opened);
  });

  testWidgets('a browse borrows the storage for as long as it runs', (
    tester,
  ) async {
    await _inScope(tester, (app) async {
      final lookup = app.container.read(cloudBrowseLookupProvider);
      final before = app.log.closed;
      for (var page = 0; page < 2; page++) {
        final result = await lookup(app.uid, CancelToken(), (adapter) async {
          await pumpEventQueue();
          return (adapter as LibraryCloudBrowse).albums(cancel: CancelToken());
        });
        expect(result, isA<Ok<Object?, SourceError>>());
      }
      await until(() => app.log.opened == app.log.closed);
      expect(app.log.closed, greaterThan(before));
      expect(app.log.closedWhileRunning, 0);
    });
  });

  testWidgets('an edit leaves the storage to the browse that runs', (
    tester,
  ) async {
    await _inScope(tester, (app) async {
      final gate = Completer<void>();
      final entered = Completer<void>();
      final running = app.container.read(cloudBrowseLookupProvider)(
        app.uid,
        CancelToken(),
        (adapter) async {
          entered.complete();
          await gate.future;
          return (adapter as LibraryCloudBrowse).albums(cancel: CancelToken());
        },
      );
      await entered.future;
      await app.repo.edit(app.uid, password: 'code-2');
      await pumpEventQueue();
      gate.complete();
      expect(await running, isA<Ok<Object?, SourceError>>());
      await until(() => app.log.opened == app.log.closed);
      expect(app.log.closedWhileRunning, 0);
    });
  });

  testWidgets('a song added with a cover gets it into the library', (
    tester,
  ) async {
    await _inScope(tester, (app) async {
      app.server.covers['c1'] = Uint8List.fromList([0x89, 0x50, 0x4e, 0x47]);
      // The cover is still being fetched when the one-shot storage is let go.
      final gate = app.log.gate = Completer<void>();
      await app.container.read(browseTrackWriterProvider).addToLibrary(
        app.uid,
        [
          CloudSongItem(
            accountUid: app.uid,
            locator: 's1',
            relPath: '',
            revision: 'r1',
            serverTags: const CloudSongTags(title: 'T', coverRef: 'c1'),
          ),
        ],
      );
      await until(() => app.log.running == 1);
      await tester.pump();
      await pumpEventQueue();
      gate.complete();
      await until(() async {
        final track = await app.db.select(app.db.tracks).getSingle();
        return track.coverKey == 'new-cover';
      }, what: 'the cover of the song');
      await until(() => app.log.opened == app.log.closed);
      expect(app.log.closedWhileRunning, 0);
    });
  });

  for (final (name, drop)
      in <(String, Future<void> Function(_App, CloudAccountSessions))>[
        (
          'another song is refused',
          (app, sessions) async => sessions.reportAuthFailed(app.uid),
        ),
        (
          'the account is edited',
          (app, sessions) async {
            await app.repo.edit(app.uid, password: 'code-2');
          },
        ),
      ]) {
    test('an offline read ends although $name', () async {
      final app = await _App.start();
      final sessions = await app.sessions();
      final track = await app.song('s1');
      final bytes = CloudTrackBytes(
        db: app.db,
        sessions: sessions,
        usable: (_) => true,
      );
      final opening = bytes.open(track, start: 0, cancel: CancelToken());
      await until(() => app.log.bodies.isNotEmpty);
      final body = app.log.bodies.single
        ..add(_audio.sublist(0, _audio.length - 3));
      final opened = await opening as TrackBody;

      await drop(app, sessions);
      await pumpEventQueue();
      final read = opened.bytes.expand((chunk) => chunk).toList();
      body.add(_audio.sublist(_audio.length - 3));
      unawaited(body.close());

      expect(await read, hasLength(_audio.length));
      await until(() => app.log.opened == app.log.closed);
      expect(app.log.closedWhileRunning, 0);
    });
  }

  test('an offline read stopped half way returns the provider', () async {
    final app = await _App.start();
    final sessions = await app.sessions();
    final bytes = CloudTrackBytes(
      db: app.db,
      sessions: sessions,
      usable: (_) => true,
    );
    final opened = await bytes.open(
      await app.song('s1'),
      start: 10,
      cancel: CancelToken(),
    ) as TrackBody;
    final read = opened.bytes.listen((_) {});
    sessions.reportAuthFailed(app.uid);
    await pumpEventQueue();
    expect(app.log.opened, app.log.closed + 1);
    await read.cancel();
    await until(() => app.log.opened == app.log.closed);
    expect(app.log.closedWhileRunning, 0);
  });

  test('a body nobody listens to does not keep the provider', () async {
    final app = await _App.start();
    final sessions = await app.sessions();
    final bytes = CloudTrackBytes(
      db: app.db,
      sessions: sessions,
      usable: (_) => true,
      limits: const ProxyLimits(openDeadline: Duration(milliseconds: 30)),
    );
    await bytes.open(await app.song('s1'), start: 10, cancel: CancelToken());
    sessions.reportAuthFailed(app.uid);
    await until(() => app.log.opened == app.log.closed);
  });

  test('lyrics that are being read keep the provider', () async {
    final app = await _App.start();
    final sessions = await app.sessions();
    app.server.lyrics['s1'] = 'words';
    final lyrics = CloudLyricsImpl.fromSessions(sessions);
    addTearDown(lyrics.dispose);
    final gate = app.log.gate = Completer<void>();
    final fetch = lyrics.fetch(app.uid, 's1', cancel: CancelToken());
    await pumpEventQueue();
    sessions.reportAuthFailed(app.uid);
    await pumpEventQueue();
    gate.complete();
    expect((await fetch)?.text, 'words');
    await until(() => app.log.opened == app.log.closed);
    expect(app.log.closedWhileRunning, 0);
  });

  test('a song refresh keeps the provider', () async {
    final app = await _App.start();
    final sessions = await app.sessions();
    final track = await app.song('s1');
    Future<void> refused(String uid) async {}
    final refresh = CloudSongRefresh(
      app.db,
      providerFor: (uid) => sessions
          .providerFor(uid)
          .fold<StorageProvider?>((p) => p, (_) => null),
      borrow: sessions.borrow,
      traitsOf: (_) => _Source(app.server, app.log).traits,
      reportAuthFailed: refused,
      covers: app.container.read(cloudCoverRefImportProvider),
    );
    final gate = app.log.gate = Completer<void>();
    final running = refresh.refresh(track);
    await until(() => app.log.running == 1);
    sessions.reportAuthFailed(app.uid);
    await pumpEventQueue();
    gate.complete();
    await running;
    await until(() => app.log.opened == app.log.closed);
    expect(app.log.closedWhileRunning, 0);
  });

  test('a folder level being read keeps the storage', () async {
    final (:connections, :log) = _connections();
    final provider = connections.openAccount(_account);
    final gate = log.gate = Completer<void>();
    final level = FolderCloudPickerSource(
      'Cloud',
      () async => provider,
      borrow: connections.borrow,
    ).level('', cancelled: () => false);
    await until(() => log.running == 1);
    unawaited(connections.giveBack(provider));
    gate.complete();
    await level;
    await until(() => log.closed == 1);
    expect(log.closedWhileRunning, 0);
  });

  test('a playing song keeps the provider until it ends', () async {
    final app = await _App.start();
    final sessions = await app.sessions();
    final cloud = CloudRemotePlayback(
      db: app.db,
      sessions: sessions,
      limits: const ProxyLimits(
        chunkBytes: 1024,
        readBytes: 512,
        markerScan: 64,
        minChunkProgress: 1,
      ),
    );
    addTearDown(cloud.close);
    final source = (await app.repo.accounts.find(app.uid))!.source;
    final track = await app.song('s1');
    final url = await cloud.urlFor(
      RemoteTrackRef(
        sourceId: source.id,
        locator: 's1',
        trackId: track,
        account: null,
        durationMs: 1000,
        origin: CloudOrigin(app.uid, kind: 'fake-cloud'),
      ),
    ) as RemoteStream;
    final options = cloud.openOptionsFor(
      url.uri,
      abandoned: Completer<void>().future,
    );
    await until(() => app.log.bodies.isNotEmpty);
    app.log.bodies.single
      ..add(_audio.sublist(0, 1024))
      ..close();
    expect(await options, isNotNull);

    sessions.reportAuthFailed(app.uid);
    await pumpEventQueue();
    expect(app.log.opened, app.log.closed + 1);
    await cloud.close();
    await until(() => app.log.opened == app.log.closed);
  });

  test('a cancelled login check is not closed while it runs', () async {
    final app = await _App.start();
    final gate = app.log.gate = Completer<void>();
    final token = CancelToken();
    final opened = app.log.opened;
    final add = checkingRepository(
      app.repo,
      token,
    ).add('fake-cloud', '', null, 'code-2', 'Again');
    final refused = expectLater(add, _cancelled);
    await pumpEventQueue();
    token.cancel();
    await refused;
    expect(app.log.closed, opened);
    gate.complete();
    await until(() => app.log.opened == app.log.closed);
    expect(app.log.closedWhileRunning, 0);
  });

  test('a login check past its time is not closed while it runs', () async {
    final app = await _App.start();
    final gate = app.log.gate = Completer<void>();
    // The check's own deadline, fired by hand.
    final deadlines = <void Function()>[];
    final add = runZoned(
      () => checkingRepository(
        app.repo,
        CancelToken(),
      ).add('fake-cloud', '', null, 'code-2', 'Again'),
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, callback) {
          if (duration < const Duration(seconds: 5)) {
            return parent.createTimer(zone, duration, callback);
          }
          deadlines.add(callback);
          return parent.createTimer(zone, const Duration(days: 1), () {});
        },
      ),
    );
    final timedOut = expectLater(
      add,
      throwsA(
        isA<SourceError>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.timeout,
        ),
      ),
    );
    await until(() => app.log.running == 1);
    deadlines.single();
    await timedOut;
    expect(app.log.closed, app.log.opened - 1);
    gate.complete();
    await until(() => app.log.opened == app.log.closed);
    expect(app.log.closedWhileRunning, 0);
  });
}
