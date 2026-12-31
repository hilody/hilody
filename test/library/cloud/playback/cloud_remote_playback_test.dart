import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_play_touch.dart';
import 'package:hilody/src/library/state/cloud/cloud_accounts_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_sync_controller.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/library/data/cloud/cloud_connections.dart';
import 'package:hilody/src/library/data/cloud/cloud_credentials.dart';
import 'package:hilody/src/library/data/cloud/playback/cloud_account_sessions.dart';
import 'package:hilody/src/library/data/cloud/playback/cloud_proxy_paths.dart';
import 'package:hilody/src/library/data/cloud/playback/cloud_remote_playback.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/data/db_track_title_lookup.dart';
import 'package:hilody/src/playback/data/media_kit_engine.dart';
import 'package:hilody/src/playback/data/mpv_options.dart';
import 'package:hilody/src/playback/data/play_log_writer.dart';
import 'package:hilody/src/playback/data/playable_resolver.dart';
import 'package:hilody/src/playback/data/queue_repository.dart';
import 'package:hilody/src/playback/data/remote_open_coordinator.dart'
    show OpenClock, RemoteOpenCoordinator;
import 'package:hilody/src/playback/data/routed_remote_playback.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_refusal.dart';
import 'package:hilody/src/playback/data/stream_proxy/upstream_opener.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:hilody/src/playback/domain/remote_origin.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/playback/state/listen_recorder.dart';
import 'package:hilody/src/playback/state/player_controller.dart';
import 'package:hilody_subsonic/hilody_subsonic.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:logging/logging.dart';

import '../../../database/support/test_db.dart';
import '../../../online/proxy/support/sniff_bytes.dart';
import '../../../playback/support/controller_harness.dart';
import '../../../support/async_settle.dart';
import '../../../support/memory_settings_store.dart';
import '../../../support/test_app_paths.dart';
import '../../../support/test_cloud_connections.dart';

class _FakeNetworkCost implements NetworkCost {
  NetworkCostLevel _current = NetworkCostLevel.unmetered;
  final _changes = StreamController<NetworkCostLevel>.broadcast();
  @override
  NetworkCostLevel get current => _current;
  @override
  Stream<NetworkCostLevel> get changes => _changes.stream;
  void set(NetworkCostLevel level) {
    _current = level;
    _changes.add(level);
  }

  @override
  Future<void> dispose() => _changes.close();
}

class _FakeCloudProvider implements StorageProvider {
  _FakeCloudProvider(this.onOpenRange);
  final Future<Result<SourceStreamResponse, SourceError>> Function(
    String locator,
    int start,
    int? endInclusive,
    CancelToken cancel,
  )
  onOpenRange;

  @override
  Future<Result<SourceStreamResponse, SourceError>> openRange(
    String locator, {
    required int start,
    int? endInclusive,
    SourcePriority priority = SourcePriority.playback,
    required CancelToken cancel,
  }) => onOpenRange(locator, start, endInclusive, cancel);

  @override
  Future<Result<ConnectionResult, SourceError>> connect({
    required CancelToken cancel,
  }) async => const Ok(ConnectionResult(auth: {}));

  @override
  Future<Result<Uint8List?, SourceError>> fetchCover(
    String locator, {
    required CancelToken cancel,
  }) async => const Ok(null);

  @override
  Future<Result<String?, SourceError>> fetchLyrics(
    String locator, {
    required CancelToken cancel,
  }) async => const Ok(null);

  @override
  Future<Result<CloudFolderPage, SourceError>> browseFolders(
    String? folderId, {
    String? pageToken,
    required CancelToken cancel,
  }) async => const Ok(CloudFolderPage(folders: []));
}

/// Traits say songs can be refreshed, the provider cannot.
class _MisfitSource implements CloudSource {
  @override
  String get kind => SourceKind.webdav;
  @override
  CloudSourceTraits get traits => const SubsonicSource().traits;
  @override
  StorageProvider open(CloudOpenRequest request) =>
      _FakeCloudProvider((_, _, _, _) => throw StateError('never asked'));
  @override
  Object? browse(StorageProvider provider, String accountUid) => null;
  @override
  Result<String, SourceAddressError> normalizeRoot(String input) => Ok(input);
  @override
  bool sameServer(String rootA, String rootB) => rootA == rootB;
}

class _StepClock implements OpenClock {
  DateTime _now = DateTime(2026);
  @override
  DateTime now() => _now;
  void advance(Duration by) => _now = _now.add(by);
  @override
  Timer timer(Duration delay, void Function() callback) =>
      Timer(delay, callback);
}

Future<({int status, Map<String, String> headers, Uint8List body})> _fetch(
  Uri uri, {
  String method = 'GET',
  String? range,
}) async {
  final client = HttpClient();
  try {
    final req = await client.openUrl(method, uri);
    if (range != null) req.headers.set('range', range);
    final res = await req.close();
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in res) {
      bytes.add(chunk);
    }
    final headers = <String, String>{};
    res.headers.forEach((k, v) => headers[k.toLowerCase()] = v.join(', '));
    return (status: res.statusCode, headers: headers, body: bytes.takeBytes());
  } finally {
    client.close(force: true);
  }
}

void main() {
  late AppDatabase db;
  late _FakeNetworkCost network;
  late Set<String> needsLoginUids;
  late List<String> authFailedUids;
  late Map<String, StorageProvider> providers;
  late CloudAccountSessions sessions;
  late CloudRemotePlayback cloud;
  late LocalPlayableResolver resolver;

  Future<({int id, String uid})> addCloudAccount({
    required String kind,
    required String name,
    String root = 'https://secret-cloud.internal:8443/music',
    String user = 'alice',
  }) async {
    final sourceId = await addSource(db, kind: kind, name: name, root: root);
    await (db.update(db.sources)..where((s) => s.id.equals(sourceId))).write(
      SourcesCompanion(
        account: Value(user),
        configJson: Value(cloudConfig('{}', {'password': 'secret-pw'})),
      ),
    );
    await db
        .into(db.sourceMounts)
        .insert(
          SourceMountsCompanion.insert(sourceId: Value(sourceId), addedAt: 1),
        );
    final row = await (db.select(
      db.sources,
    )..where((s) => s.id.equals(sourceId))).getSingle();
    return (id: sourceId, uid: row.uid);
  }

  setUp(() {
    db = openTestDb();
    network = _FakeNetworkCost();
    needsLoginUids = {};
    authFailedUids = [];
    providers = {};
    sessions = CloudAccountSessions(
      db,
      testCloudConnections(
        (kind, request) => providers['$kind:${request.user}']!,
      ),
      isNeedsLogin: needsLoginUids.contains,
      onAuthFailed: (uid) {
        needsLoginUids.add(uid);
        authFailedUids.add(uid);
      },
    );
    cloud = CloudRemotePlayback(
      db: db,
      sessions: sessions,
      networkCost: network,
      limits: const ProxyLimits(
        chunkBytes: 1024,
        readBytes: 512,
        markerScan: 64,
        minChunkProgress: 1,
        startLostAfter: Duration(seconds: 3),
        reconnectDelay: Duration(milliseconds: 5),
        reconnectDelayCap: Duration(milliseconds: 10),
      ),
    );
    resolver = LocalPlayableResolver(
      db,
      remote: RoutedRemotePlayback(
        plugin: const NoRemotePlayback(),
        cloud: cloud,
      ),
    );
  });

  tearDown(() async {
    await cloud.close();
    await sessions.close();
    await network.dispose();
    await db.close();
  });

  test('resolves WebDAV present, WebDAV remote and Subsonic remote to loopback URLs without server URL or locator', () async {
    final dav = await addCloudAccount(
      kind: SourceKind.webdav,
      name: 'Nextcloud',
      user: 'dav-user',
    );
    final sub = await addCloudAccount(
      kind: SourceKind.subsonic,
      name: 'Navidrome',
      user: 'sub-user',
    );
    final davPresent = TrackId(
      await addTrack(db, dav.id, locator: 'Albums/Secret Song.flac'),
    );
    final davRemote = TrackId(
      await addTrack(
        db,
        dav.id,
        locator: 'Outside/Browsed.ogg',
        status: TrackStatus.remote,
      ),
    );
    final subRemote = TrackId(
      await addTrack(
        db,
        sub.id,
        locator: 'sub-id-99',
        status: TrackStatus.remote,
      ),
    );

    final resolved = await resolver.resolve([davPresent, davRemote, subRemote]);

    final s1 = resolved[davPresent] as RemoteStream;
    final s2 = resolved[davRemote] as RemoteStream;
    final s3 = resolved[subRemote] as RemoteStream;

    expect(s1.origin, CloudOrigin(dav.uid, kind: SourceKind.webdav));
    expect(s1.sourceName, 'Nextcloud');
    expect(s1.uri.host, '127.0.0.1');
    expect(s1.uri.pathSegments[1], 'source-cloud');
    expect(s1.uri.pathSegments[2], dav.uid);
    expect(s1.uri.pathSegments[3], '${davPresent.value}');
    expect(s1.uri.toString(), isNot(contains('Secret')));
    expect(s1.uri.toString(), isNot(contains('secret-cloud')));

    expect(s2.origin, CloudOrigin(dav.uid, kind: SourceKind.webdav));
    expect(s2.uri.pathSegments[3], '${davRemote.value}');

    expect(s3.origin, CloudOrigin(sub.uid, kind: SourceKind.subsonic));
    expect(s3.sourceName, 'Navidrome');
    expect(s3.uri.pathSegments[3], '${subRemote.value}');
  });

  test(
    'resolver handles needsLogin, cloud_gone, cue, tombstone and revive',
    () async {
      final sub = await addCloudAccount(
        kind: SourceKind.subsonic,
        name: 'Navidrome',
        user: 'sub-user',
      );
      final dav = await addCloudAccount(
        kind: SourceKind.webdav,
        name: 'Nextcloud',
        user: 'dav-user',
      );
      final track = TrackId(
        await addTrack(db, sub.id, locator: 'id-1', status: TrackStatus.remote),
      );
      final cueTrack = TrackId(
        await addTrack(db, dav.id, locator: 'Album/disc.flac#1'),
      );

      // CUE rule still wins over cloud port.
      expect(
        (await resolver.resolve([cueTrack]))[cueTrack],
        const Unplayable(UnplayableReason.cue),
      );

      // needsLogin makes urlFor return Unplayable(remote).
      needsLoginUids.add(sub.uid);
      expect(
        (await resolver.resolve([track]))[track],
        const Unplayable(UnplayableReason.remote),
      );
      needsLoginUids.clear();
      expect((await resolver.resolve([track]))[track], isA<RemoteStream>());

      // scan_error = 'cloud_gone' resolves to Unplayable(missing) with origin.
      await (db.update(db.tracks)..where((t) => t.id.equals(track.value)))
          .write(const TracksCompanion(scanError: Value('cloud_gone')));
      expect(
        (await resolver.resolve([track]))[track],
        Unplayable(
          UnplayableReason.missing,
          origin: CloudOrigin(sub.uid, kind: SourceKind.subsonic),
        ),
      );

      // Clearing cloud_gone makes it playable again.
      await (db.update(db.tracks)..where((t) => t.id.equals(track.value)))
          .write(const TracksCompanion(scanError: Value(null)));
      expect((await resolver.resolve([track]))[track], isA<RemoteStream>());

      // Tombstone source resolves to remote; revive makes it playable again.
      await (db.update(db.sources)..where((s) => s.id.equals(sub.id))).write(
        const SourcesCompanion(deletedAt: Value(12345)),
      );
      await pumpEventQueue();
      expect(
        (await resolver.resolve([track]))[track],
        const Unplayable(UnplayableReason.remote),
      );

      await (db.update(db.sources)..where((s) => s.id.equals(sub.id))).write(
        const SourcesCompanion(deletedAt: Value(null)),
      );
      await pumpEventQueue();
      expect((await resolver.resolve([track]))[track], isA<RemoteStream>());
    },
  );

  test(
    'bytes from the source clear stale unreachable status, held ones do not',
    () async {
      final c = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          networkCostProvider.overrideWithValue(network),
          cloudAccountSessionsProvider.overrideWithValue(sessions),
          // The stream cache reads both; no folder is made under this one.
          appPathsProvider.overrideWithValue(
            TestAppPaths.under(Directory('/nonexistent'), create: false),
          ),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        ],
      );
      addTearDown(c.dispose);
      final account = await addCloudAccount(
        kind: SourceKind.subsonic,
        name: 'Radio',
      );
      final id = TrackId(
        await addTrack(
          db,
          account.id,
          locator: 'song',
          status: TrackStatus.remote,
        ),
      );
      final bytes = Uint8List.fromList([...text('fLaC'), ...zeros(512)]);
      providers['subsonic:alice'] = _FakeCloudProvider(
        (_, _, _, _) async => Ok(
          SourceStreamResponse(
            status: 200,
            headers: {'content-length': '${bytes.length}'},
            body: Stream.value(bytes),
            close: () {},
          ),
        ),
      );
      final sync = c.read(cloudSyncProvider);
      sync.reportError(
        account.uid,
        const SourceError(SourceErrorKind.unreachable),
      );
      final playback = c.read(cloudPlaybackProvider);
      final local = LocalPlayableResolver(
        db,
        remote: RoutedRemotePlayback(
          plugin: const NoRemotePlayback(),
          cloud: playback,
        ),
      );
      final stream = (await local.resolve([id]))[id]! as RemoteStream;
      expect(
        await playback.openOptionsFor(
          stream.uri,
          abandoned: Completer<void>().future,
        ),
        isNotNull,
      );
      expect(sync.status(account.uid).phase, SyncPhase.idle);

      // Lost again while the stream lives: joining it asks the source nothing.
      const lost = SourceError(SourceErrorKind.unreachable);
      sync.reportError(account.uid, lost);
      expect(
        await playback.openOptionsFor(
          stream.uri,
          abandoned: Completer<void>().future,
        ),
        isNotNull,
      );
      expect(sync.status(account.uid).phase, SyncPhase.failed);

      // A seek, a reconnect or the next chunk asks it.
      final conn = playback.connectionFor(
        playback.lookup(stream.uri.toString())!,
      )!;
      final chunk = await conn.opener.open(
        conn.target,
        0,
        null,
        cancel: CancelToken(),
        deadline: const Duration(seconds: 5),
      );
      expect(chunk, isA<Ok<ChunkResult, RemoteFailure?>>());
      expect(sync.status(account.uid).phase, SyncPhase.idle);
    },
  );

  test('streams FLAC with 206 Range seek, HEAD, 416 and prepare warming without leaking URLs or tokens', () async {
    final prevLevel = Logger.root.level;
    Logger.root.level = Level.ALL;
    final logs = <String>[];
    final logSub = Logger.root.onRecord.listen(
      (r) => logs.add('${r.message} ${r.error ?? ''}'),
    );
    addTearDown(() async {
      Logger.root.level = prevLevel;
      await logSub.cancel();
    });

    final flacBytes = Uint8List.fromList([
      ...'fLaC'.codeUnits,
      for (var i = 4; i < 2500; i++) i % 251,
    ]);
    var openCalls = 0;
    final firstOpen = Completer<void>();
    providers['webdav:dav-user'] = _FakeCloudProvider((
      locator,
      start,
      end,
      cancel,
    ) async {
      openCalls++;
      if (!firstOpen.isCompleted) firstOpen.complete();
      final to = end != null && end < flacBytes.length
          ? end
          : flacBytes.length - 1;
      final slice = flacBytes.sublist(start, to + 1);
      return Ok(
        SourceStreamResponse(
          status: 206,
          headers: {
            'content-range': 'bytes $start-$to/${flacBytes.length}',
            'content-length': '${slice.length}',
          },
          body: Stream.value(slice),
          close: () {},
        ),
      );
    });

    final dav = await addCloudAccount(
      kind: SourceKind.webdav,
      name: 'Nextcloud',
      user: 'dav-user',
    );
    final id = TrackId(await addTrack(db, dav.id, locator: 'Jazz/Blue.flac'));
    final stream = (await resolver.resolve([id]))[id]! as RemoteStream;

    // Prepare warms the playthrough ahead of openOptionsFor (not servable until counted).
    cloud.prepare(stream.uri);
    await firstOpen.future.timeout(const Duration(seconds: 2));
    await until(
      () => cloud.lookup(stream.uri.toString())?.opened.isCompleted == true,
      timeout: const Duration(seconds: 2),
      what: 'prepared playthrough finishes sniff',
    );
    expect(openCalls, 1);
    expect(await cloud.canServe(stream.uri.toString()), isFalse);

    final abandoned = Completer<void>();
    addTearDown(() {
      if (!abandoned.isCompleted) abandoned.complete();
    });
    final options = await cloud.openOptionsFor(
      stream.uri,
      abandoned: abandoned.future,
    );
    expect(options?.format, 'flac');
    expect(openCalls, 1, reason: 'openOptionsFor adopts prepared playthrough');

    // HEAD returns headers and empty body.
    final head = await _fetch(stream.uri, method: 'HEAD');
    expect(head.status, 200);
    expect(head.headers['content-type'], 'audio/flac');
    expect(head.headers['content-length'], '${flacBytes.length}');
    expect(head.body, isEmpty);

    // Full GET streams entire FLAC body.
    final full = await _fetch(stream.uri);
    expect(full.status, 200);
    expect(full.body, flacBytes);

    // Range seek returns exact 206 slice.
    final partial = await _fetch(stream.uri, range: 'bytes=1500-1999');
    expect(partial.status, 206);
    expect(
      partial.headers['content-range'],
      'bytes 1500-1999/${flacBytes.length}',
    );
    expect(partial.body, flacBytes.sublist(1500, 2000));

    // Out-of-range returns 416.
    final past = await _fetch(stream.uri, range: 'bytes=99999-');
    expect(past.status, 416);

    // Non-numeric trackId returns 404.
    final badUri = stream.uri.replace(
      pathSegments: [
        stream.uri.pathSegments[0],
        'source-cloud',
        dav.uid,
        'not-a-number',
      ],
    );
    expect((await _fetch(badUri)).status, 404);

    final token = stream.uri.pathSegments.first;
    expect(logs, isNotEmpty);
    expect(
      logs.where(
        (m) =>
            m.contains('secret-cloud') ||
            m.contains('secret-pw') ||
            m.contains('Blue.flac') ||
            m.contains(token) ||
            m.contains(stream.uri.toString()) ||
            m.contains('127.0.0.1:') ||
            m.contains('http://') ||
            m.contains('https://'),
      ),
      isEmpty,
    );
  });

  test(
    'streams OGG sequentially over loopback when server ignores Range (200)',
    () async {
      final oggBytes = Uint8List.fromList([
        ...'OggS'.codeUnits,
        for (var i = 4; i < 1200; i++) (i * 3) % 251,
      ]);
      providers['subsonic:sub-user'] = _FakeCloudProvider((
        locator,
        start,
        end,
        cancel,
      ) async {
        return Ok(
          SourceStreamResponse(
            status: 200,
            headers: {'content-length': '${oggBytes.length}'},
            body: Stream.value(oggBytes),
            close: () {},
          ),
        );
      });

      final sub = await addCloudAccount(
        kind: SourceKind.subsonic,
        name: 'Gonic',
        user: 'sub-user',
      );
      final id = TrackId(
        await addTrack(db, sub.id, locator: 's-42', status: TrackStatus.remote),
      );
      final stream = (await resolver.resolve([id]))[id]! as RemoteStream;
      final abandoned = Completer<void>();
      addTearDown(() {
        if (!abandoned.isCompleted) abandoned.complete();
      });

      final options = await cloud.openOptionsFor(
        stream.uri,
        abandoned: abandoned.future,
      );
      expect(options?.format, 'ogg');

      final seeked = await _fetch(stream.uri, range: 'bytes=600-899');
      expect(seeked.status, 206);
      expect(seeked.body, oggBytes.sublist(600, 900));
    },
  );

  for (final (name, source, kind, cause) in [
    ('no source', null, RemoteFailureKind.sourceRemoved, null),
    (
      'a source that does not fit its traits',
      _MisfitSource(),
      RemoteFailureKind.track,
      RemoteFailureCause.other,
    ),
  ]) {
    test('$name is not a login problem', () async {
      final http = SourceHttpClient();
      addTearDown(http.close);
      final own = CloudAccountSessions(
        db,
        CloudConnections(
          http: http,
          sourceOf: (_) => source,
          blockOf: (_) => null,
        ),
        isNeedsLogin: needsLoginUids.contains,
        onAuthFailed: authFailedUids.add,
      );
      final port = CloudRemotePlayback(db: db, sessions: own);
      addTearDown(() async {
        await port.close();
        await own.close();
      });
      final dav = await addCloudAccount(kind: SourceKind.webdav, name: 'N');
      final id = TrackId(await addTrack(db, dav.id, locator: 'a.ogg'));
      final stream =
          (await LocalPlayableResolver(db, remote: port).resolve([id]))[id]!
              as RemoteStream;

      expect(
        await port.openOptionsFor(
          stream.uri,
          abandoned: Completer<void>().future,
        ),
        isNull,
      );
      final failure = await port.failureOf(stream.uri);
      expect((failure?.kind, failure?.cause), (kind, cause));
      expect(authFailedUids, isEmpty);
    });
  }

  test('openOptionsFor records formatUnsupported, authRequired, gone and busy cleanly', () async {
    final sub = await addCloudAccount(
      kind: SourceKind.subsonic,
      name: 'Navidrome',
      user: 'sub-user',
    );
    final id = TrackId(
      await addTrack(db, sub.id, locator: 's-1', status: TrackStatus.remote),
    );
    final stream = (await resolver.resolve([id]))[id]! as RemoteStream;

    // 1. HTML response -> formatUnsupported.
    final html = Uint8List.fromList([
      ...text('<html>not audio</html>'),
      ...zeros(128),
    ]);
    late Future<Result<SourceStreamResponse, SourceError>> Function() step;
    providers['subsonic:sub-user'] = _FakeCloudProvider((_, _, _, _) => step());

    step = () async => Ok(
      SourceStreamResponse(
        status: 200,
        headers: {'content-length': '${html.length}'},
        body: Stream.value(html),
        close: () {},
      ),
    );
    expect(
      await cloud.openOptionsFor(
        stream.uri,
        abandoned: Completer<void>().future,
      ),
      isNull,
    );
    final fmtFail = await cloud.failureOf(stream.uri);
    expect(fmtFail?.cause, RemoteFailureCause.formatUnsupported);

    // 2. 404 -> track failure gone.
    step = () async =>
        const Err(SourceError(SourceErrorKind.notFound, statusCode: 404));
    expect(
      await cloud.openOptionsFor(
        stream.uri,
        abandoned: Completer<void>().future,
      ),
      isNull,
    );
    final goneFail = await cloud.failureOf(stream.uri);
    expect(goneFail?.kind, RemoteFailureKind.track);
    expect(goneFail?.cause, RemoteFailureCause.gone);

    // 3. Server unreachable while online -> busy (source failure), track stays intact.
    step = () async => const Err(SourceError(SourceErrorKind.unreachable));
    expect(
      await cloud.openOptionsFor(
        stream.uri,
        abandoned: Completer<void>().future,
      ),
      isNull,
    );
    final busyFail = await cloud.failureOf(stream.uri);
    expect(busyFail?.kind, RemoteFailureKind.busy);
    final rowAfterDown = await (db.select(
      db.tracks,
    )..where((t) => t.id.equals(id.value))).getSingle();
    expect(rowAfterDown.status, TrackStatus.remote);
    expect(rowAfterDown.scanError, isNull);

    // 4. 401 -> authRequired + reportAuthFailed(uid).
    step = () async =>
        const Err(SourceError(SourceErrorKind.authFailed, statusCode: 401));
    expect(
      await cloud.openOptionsFor(
        stream.uri,
        abandoned: Completer<void>().future,
      ),
      isNull,
    );
    final authFail = await cloud.failureOf(stream.uri);
    expect(authFail?.kind, RemoteFailureKind.authRequired);
    expect(authFailedUids, [sub.uid]);
  });

  test('startLost reports offline when unfed stream hits offline retries past threshold', () async {
    final stepClock = _StepClock();
    final customCloud = CloudRemotePlayback(
      db: db,
      sessions: sessions,
      networkCost: network,
      clock: stepClock,
      limits: const ProxyLimits(
        chunkBytes: 64,
        readBytes: 64,
        markerScan: 16,
        minChunkProgress: 1,
        startLostAfter: Duration(seconds: 3),
        reconnectDelay: Duration(milliseconds: 5),
        reconnectDelayCap: Duration(milliseconds: 5),
      ),
    );
    addTearDown(customCloud.close);
    final customResolver = LocalPlayableResolver(
      db,
      remote: RoutedRemotePlayback(
        plugin: const NoRemotePlayback(),
        cloud: customCloud,
      ),
    );

    final flacBytes = Uint8List.fromList([
      ...'fLaC'.codeUnits,
      ...List.filled(200, 0x11),
    ]);
    var calls = 0;
    final secondCall = Completer<void>();
    providers['webdav:dav-user'] = _FakeCloudProvider((
      locator,
      start,
      end,
      cancel,
    ) async {
      calls++;
      if (calls == 1) {
        // Initial open/sniff succeeds.
        final slice = flacBytes.sublist(0, 64);
        return Ok(
          SourceStreamResponse(
            status: 206,
            headers: {
              'content-range': 'bytes 0-63/${flacBytes.length}',
              'content-length': '${slice.length}',
            },
            body: Stream.value(slice),
            close: () {},
          ),
        );
      }
      // Subsequent body fetch fails offline and clock advances past startLostAfter.
      network.set(NetworkCostLevel.offline);
      stepClock.advance(const Duration(seconds: 4));
      if (!secondCall.isCompleted) secondCall.complete();
      return const Err(SourceError(SourceErrorKind.offline));
    });

    final dav = await addCloudAccount(
      kind: SourceKind.webdav,
      name: 'Nextcloud',
      user: 'dav-user',
    );
    final id = TrackId(await addTrack(db, dav.id, locator: 'a.flac'));
    final stream = (await customResolver.resolve([id]))[id]! as RemoteStream;
    final abandoned = Completer<void>();
    addTearDown(() {
      if (!abandoned.isCompleted) abandoned.complete();
    });
    expect(
      (await customCloud.openOptionsFor(
        stream.uri,
        abandoned: abandoned.future,
      ))?.format,
      'flac',
    );
    // Request offset past sniffed head so BodyPump hits upstream while unfed.
    Object? fetchError;
    int? fetchBodyBytes;
    final reqFuture = _fetch(stream.uri, range: 'bytes=64-127').then<void>(
      (res) {
        fetchBodyBytes = res.body.length;
      },
      onError: (Object e) {
        fetchError = e;
      },
    );
    await secondCall.future.timeout(const Duration(seconds: 2));
    await until(
      () => customCloud.startLost(stream.uri) != null,
      timeout: const Duration(seconds: 2),
      what: 'startLost offline signal',
    );
    final lost = customCloud.startLost(stream.uri);
    expect(lost, isNotNull);
    expect(lost!.kind, RemoteFailureKind.offline);
    expect(lost.code, codeUnreachable);
    abandoned.complete();
    await reqFuture.timeout(const Duration(seconds: 2));
    expect(fetchError != null || fetchBodyBytes == 0, isTrue);
  });

  test('retired dead stream is refused by canServe and GET without re-opening upstream, keeping gone failure', () async {
    final flacBytes = Uint8List.fromList([
      ...'fLaC'.codeUnits,
      ...List.filled(256, 0x22),
    ]);
    var calls = 0;
    providers['webdav:dav-user'] = _FakeCloudProvider((
      locator,
      start,
      end,
      cancel,
    ) async {
      calls++;
      if (calls == 1) {
        final slice = flacBytes.sublist(0, 128);
        return Ok(
          SourceStreamResponse(
            status: 206,
            headers: {
              'content-range': 'bytes 0-127/${flacBytes.length}',
              'content-length': '${slice.length}',
            },
            body: Stream.value(slice),
            close: () {},
          ),
        );
      }
      return const Err(SourceError(SourceErrorKind.notFound, statusCode: 404));
    });

    final dav = await addCloudAccount(
      kind: SourceKind.webdav,
      name: 'Nextcloud',
      user: 'dav-user',
    );
    final id = TrackId(await addTrack(db, dav.id, locator: 'gone.flac'));
    final stream = (await resolver.resolve([id]))[id]! as RemoteStream;
    final abandoned = Completer<void>();
    addTearDown(() {
      if (!abandoned.isCompleted) abandoned.complete();
    });
    expect(
      (await cloud.openOptionsFor(
        stream.uri,
        abandoned: abandoned.future,
      ))?.format,
      'flac',
    );

    // Range GET past head hits 404 -> marks playthrough dead and records gone.
    try {
      await _fetch(stream.uri, range: 'bytes=128-255');
    } on Object {
      // Mid-body cut closes socket.
    }
    await until(
      () async =>
          (await cloud.failureOf(stream.uri))?.cause == RemoteFailureCause.gone,
      timeout: const Duration(seconds: 2),
      what: 'gone failure recorded',
    );
    final callsAfterGone = calls;

    // Retired stream is no longer servable and a later GET returns 404 with 0 upstream calls.
    expect(await cloud.canServe(stream.uri.toString()), isFalse);
    final later = await _fetch(stream.uri, range: 'bytes=128-255');
    expect(later.status, 404);
    expect(calls, callsAfterGone);

    // Original gone failure is preserved while held.
    final failure = await cloud.failureOf(stream.uri);
    expect(failure?.kind, RemoteFailureKind.track);
    expect(failure?.cause, RemoteFailureCause.gone);
  });

  test('account tombstone records sourceRemoved for active stream and preserves hold', () async {
    final stepClock = _StepClock();
    final customCloud = CloudRemotePlayback(
      db: db,
      sessions: sessions,
      networkCost: network,
      clock: stepClock,
      limits: const ProxyLimits(
        chunkBytes: 1024,
        readBytes: 512,
        markerScan: 64,
        minChunkProgress: 1,
      ),
    );
    addTearDown(customCloud.close);
    final customResolver = LocalPlayableResolver(
      db,
      remote: RoutedRemotePlayback(
        plugin: const NoRemotePlayback(),
        cloud: customCloud,
      ),
    );

    final flacBytes = Uint8List.fromList([
      ...'fLaC'.codeUnits,
      ...List.filled(128, 0x33),
    ]);
    providers['webdav:dav-user'] = _FakeCloudProvider((
      locator,
      start,
      end,
      cancel,
    ) async {
      final slice = flacBytes.sublist(0, flacBytes.length);
      return Ok(
        SourceStreamResponse(
          status: 206,
          headers: {
            'content-range':
                'bytes 0-${flacBytes.length - 1}/${flacBytes.length}',
            'content-length': '${slice.length}',
          },
          body: Stream.value(slice),
          close: () {},
        ),
      );
    });

    final dav = await addCloudAccount(
      kind: SourceKind.webdav,
      name: 'My WebDAV',
      user: 'dav-user',
    );
    final id = TrackId(await addTrack(db, dav.id, locator: 'live.flac'));
    final stream = (await customResolver.resolve([id]))[id]! as RemoteStream;
    final abandoned = Completer<void>();
    addTearDown(() {
      if (!abandoned.isCompleted) abandoned.complete();
    });
    expect(
      (await customCloud.openOptionsFor(
        stream.uri,
        abandoned: abandoned.future,
      ))?.format,
      'flac',
    );
    expect(customCloud.openPlaythroughs, 1);

    // Tombstone the source while playthrough is active.
    await (db.update(db.sources)..where((s) => s.id.equals(dav.id))).write(
      const SourcesCompanion(deletedAt: Value(99999)),
    );
    await until(
      () => customCloud.openPlaythroughs == 0,
      timeout: const Duration(seconds: 2),
      what: 'active playthrough ended on account drop',
    );

    // Advance past failureTtl while still held: failure must survive.
    stepClock.advance(const Duration(minutes: 3));
    final failure = await customCloud.failureOf(stream.uri);
    expect(failure, isNotNull);
    expect(failure!.kind, RemoteFailureKind.sourceRemoved);
    expect(failure.sourceName, 'My WebDAV');

    // Abandoning releases the hold; advancing past failureTtl then expires it.
    abandoned.complete();
    await pumpEventQueue();
    stepClock.advance(const Duration(minutes: 3));
    expect(await customCloud.failureOf(stream.uri), isNull);
  });

  test('listener death records busy for active stream and fallback rebind rejects stale port', () async {
    final stepClock = _StepClock();
    HttpServer? firstServer;
    var bindCalls = 0;
    final rebound = Completer<int>();
    final customCloud = CloudRemotePlayback(
      db: db,
      sessions: sessions,
      networkCost: network,
      clock: stepClock,
      bind: (address, port) async {
        bindCalls++;
        if (bindCalls == 2 && port != 0) {
          // Simulate previous port taken so LoopbackListener falls back to port 0.
          throw const SocketException('address in use');
        }
        final s = await HttpServer.bind(address, port);
        if (bindCalls == 1) {
          firstServer = s;
        } else if (!rebound.isCompleted) {
          rebound.complete(s.port);
        }
        return s;
      },
      limits: const ProxyLimits(
        chunkBytes: 1024,
        readBytes: 512,
        markerScan: 64,
        minChunkProgress: 1,
      ),
    );
    addTearDown(customCloud.close);
    final customResolver = LocalPlayableResolver(
      db,
      remote: RoutedRemotePlayback(
        plugin: const NoRemotePlayback(),
        cloud: customCloud,
      ),
    );

    final flacBytes = Uint8List.fromList([
      ...'fLaC'.codeUnits,
      ...List.filled(128, 0x44),
    ]);
    providers['webdav:dav-user'] = _FakeCloudProvider((
      locator,
      start,
      end,
      cancel,
    ) async {
      return Ok(
        SourceStreamResponse(
          status: 206,
          headers: {
            'content-range':
                'bytes 0-${flacBytes.length - 1}/${flacBytes.length}',
            'content-length': '${flacBytes.length}',
          },
          body: Stream.value(flacBytes),
          close: () {},
        ),
      );
    });

    final dav = await addCloudAccount(
      kind: SourceKind.webdav,
      name: 'NAS',
      user: 'dav-user',
    );
    final id = TrackId(await addTrack(db, dav.id, locator: 'rebind.flac'));
    final stream = (await customResolver.resolve([id]))[id]! as RemoteStream;
    final abandoned = Completer<void>();
    addTearDown(() {
      if (!abandoned.isCompleted) abandoned.complete();
    });
    expect(
      (await customCloud.openOptionsFor(
        stream.uri,
        abandoned: abandoned.future,
      ))?.format,
      'flac',
    );

    // Kill the underlying HttpServer -> triggers LoopbackListener._died -> _endAll + fallback rebind.
    await firstServer!.close(force: true);
    final newPort = await rebound.future.timeout(const Duration(seconds: 2));
    expect(newPort, isNot(stream.uri.port));
    expect(customCloud.openPlaythroughs, 0);

    // Advance past failureTtl while still held: busy record must survive.
    stepClock.advance(const Duration(minutes: 3));
    final downFailure = await customCloud.failureOf(stream.uri);
    expect(downFailure, isNotNull);
    expect(downFailure!.kind, RemoteFailureKind.busy);

    // Abandoning releases the hold; advancing past failureTtl then expires it.
    abandoned.complete();
    await pumpEventQueue();
    stepClock.advance(const Duration(minutes: 3));
    expect(await customCloud.failureOf(stream.uri), isNull);

    // Opening the stale-port URL after rebind is refused with busy.
    final staleResult = await customCloud.openOptionsFor(
      stream.uri,
      abandoned: Completer<void>().future,
    );
    expect(staleResult, isNull);
    final staleFailure = await customCloud.failureOf(stream.uri);
    expect(staleFailure?.kind, RemoteFailureKind.busy);
  });

  for (final mode in ['refuses', 'hangs']) {
    test(
      'handed-over next cloud track when host $mode retires after demandBudget, refuses retries with 404, and pauses controller with source notice',
      () async {
        final customCloud = CloudRemotePlayback(
          db: db,
          sessions: sessions,
          networkCost: network,
          limits: const ProxyLimits(
            chunkBytes: 1024,
            readBytes: 512,
            markerScan: 64,
            minChunkProgress: 1,
            chunkHeadDeadline: Duration(milliseconds: 35),
            demandBudget: Duration(milliseconds: 100),
            reconnectDelay: Duration(milliseconds: 10),
            reconnectDelayCap: Duration(milliseconds: 20),
          ),
        );
        addTearDown(customCloud.close);
        final customResolver = LocalPlayableResolver(
          db,
          remote: RoutedRemotePlayback(
            plugin: const NoRemotePlayback(),
            cloud: customCloud,
          ),
        );

        final flacBytes = Uint8List.fromList([
          ...'fLaC'.codeUnits,
          ...List.filled(256, 0x55),
        ]);
        var serverDown = false;
        var calls = 0;
        providers['webdav:dav-user'] = _FakeCloudProvider((
          locator,
          start,
          end,
          cancel,
        ) async {
          calls++;
          if (!serverDown) {
            final slice = flacBytes.sublist(0, 64);
            return Ok(
              SourceStreamResponse(
                status: 206,
                headers: {
                  'content-range': 'bytes 0-63/${flacBytes.length}',
                  'content-length': '${slice.length}',
                },
                body: Stream.value(slice),
                close: () {},
              ),
            );
          }
          if (mode == 'hangs') {
            return Completer<Result<SourceStreamResponse, SourceError>>()
                .future;
          }
          return const Err(SourceError(SourceErrorKind.unreachable));
        });

        final dav = await addCloudAccount(
          kind: SourceKind.webdav,
          name: 'Apache NAS',
          user: 'dav-user',
        );
        final t1 = TrackId(await addTrack(db, dav.id, locator: 'part1.flac'));
        final t2 = TrackId(await addTrack(db, dav.id, locator: 'part2.flac'));
        final resolved = await customResolver.resolve([t1, t2]);
        final stream2 = resolved[t2]! as RemoteStream;

        // Gapless hand-over opened part2 while server was still up, then its
        // cached head expired (> 60 s) before part1 finished and server stopped.
        final abandoned = Completer<void>();
        addTearDown(() {
          if (!abandoned.isCompleted) abandoned.complete();
        });
        expect(
          (await customCloud.openOptionsFor(
            stream2.uri,
            abandoned: abandoned.future,
          ))?.format,
          'flac',
        );
        customCloud.lookup(stream2.uri.toString())!.releaseHead();
        serverDown = true;

        // Drive PlayerController through natural advance to part2 (unopened).
        final h = await Harness.create(
          tracks: 0,
          remoteTracks: 0,
          remote: customCloud,
          wrapResolver: (_) => customResolver,
        );
        addTearDown(h.close);
        final hDav = await addSource(
          h.db,
          kind: SourceKind.webdav,
          name: 'Apache NAS',
          root: 'https://secret-cloud.internal:8443/music',
        );
        final q1 = TrackId(await addTrack(h.db, hDav, locator: 'part1.flac'));
        final q2 = TrackId(await addTrack(h.db, hDav, locator: 'part2.flac'));
        expect(q1, t1);
        expect(q2, t2);
        await h.c.playTracks(
          [q1, q2],
          startIndex: 0,
          shuffle: false,
          context: ctx,
        );
        await h.settle();
        h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 75)));
        await h.settle();
        h.engine.emit(
          EngineAdvanced(h.engine.nexts.where((n) => n != null).last!.token),
        );
        await h.settle();
        expect(h.c.queueState.current, 1);

        // Engine opens stream2 from proxy while server is down.
        try {
          await _fetch(stream2.uri);
        } on Object {
          // Body cut closes the socket short after demandBudget.
        }
        await until(
          () async =>
              (await customCloud.failureOf(stream2.uri))?.kind ==
              RemoteFailureKind.busy,
          timeout: const Duration(seconds: 2),
          what: 'busy failure recorded after demandBudget',
        );
        final callsAfterCut = calls;

        // Playthrough is retired: retry GET immediately returns 404 with 0 upstream calls.
        expect(await customCloud.canServe(stream2.uri.toString()), isFalse);
        final retry = await _fetch(stream2.uri);
        expect(retry.status, 404);
        expect(calls, callsAfterCut);

        // startLost surfaces the busy failure so controller pauses with notice even
        // if the engine does not emit EngineFailed.
        final lost = customCloud.startLost(stream2.uri);
        expect(lost?.kind, RemoteFailureKind.busy);
        expect(lost?.sourceName, 'Apache NAS');

        await h.advanceStall(const Duration(seconds: 1));
        expect(h.c.intent, PlayIntent.paused);
        expect(h.c.queueState.current, 1);
        final paused = h.notices.whereType<PausedSourceBusy>().toList();
        expect(paused, hasLength(1));
        expect(paused.single.sourceName, 'Apache NAS');

        // Fresh open while host is still down finishes within chunkHeadDeadline
        // and records busy (prepare or Next path).
        final t3 = TrackId(await addTrack(db, dav.id, locator: 'part3.flac'));
        final stream3 =
            (await customResolver.resolve([t3]))[t3]! as RemoteStream;
        final abandoned3 = Completer<void>();
        addTearDown(() {
          if (!abandoned3.isCompleted) abandoned3.complete();
        });
        customCloud.prepare(stream3.uri);
        final open3 = await customCloud.openOptionsFor(
          stream3.uri,
          abandoned: abandoned3.future,
        );
        expect(open3, isNull);
        final f3 = await customCloud.failureOf(stream3.uri);
        expect(f3?.kind, RemoteFailureKind.busy);
        expect(f3?.sourceName, 'Apache NAS');
      },
    );

    test(
      'handed-over next cloud track that fetches a 64-byte head then $mode pauses unopened controller with source notice',
      () async {
        final customCloud = CloudRemotePlayback(
          db: db,
          sessions: sessions,
          networkCost: network,
          limits: const ProxyLimits(
            chunkBytes: 1024,
            readBytes: 512,
            markerScan: 64,
            minChunkProgress: 1,
            chunkHeadDeadline: Duration(milliseconds: 35),
            demandBudget: Duration(milliseconds: 100),
            reconnectDelay: Duration(milliseconds: 10),
            reconnectDelayCap: Duration(milliseconds: 20),
          ),
        );
        addTearDown(customCloud.close);
        final customResolver = LocalPlayableResolver(
          db,
          remote: RoutedRemotePlayback(
            plugin: const NoRemotePlayback(),
            cloud: customCloud,
          ),
        );

        final flacBytes = Uint8List.fromList([
          ...'fLaC'.codeUnits,
          ...List.filled(256, 0x55),
        ]);
        var failAfterHead = false;
        providers['webdav:dav-user'] = _FakeCloudProvider((
          locator,
          start,
          end,
          cancel,
        ) async {
          if (!failAfterHead || start == 0) {
            final slice = flacBytes.sublist(0, 64);
            return Ok(
              SourceStreamResponse(
                status: 206,
                headers: {
                  'content-range': 'bytes 0-63/${flacBytes.length}',
                  'content-length': '${slice.length}',
                },
                body: Stream.value(slice),
                close: () {},
              ),
            );
          }
          if (mode == 'hangs') {
            return Completer<Result<SourceStreamResponse, SourceError>>()
                .future;
          }
          return const Err(SourceError(SourceErrorKind.unreachable));
        });

        final dav = await addCloudAccount(
          kind: SourceKind.webdav,
          name: 'Apache NAS',
          user: 'dav-user',
        );
        final t1 = TrackId(await addTrack(db, dav.id, locator: 'head1.flac'));
        final t2 = TrackId(await addTrack(db, dav.id, locator: 'head2.flac'));
        final resolved = await customResolver.resolve([t1, t2]);
        final stream2 = resolved[t2]! as RemoteStream;

        final abandoned = Completer<void>();
        addTearDown(() {
          if (!abandoned.isCompleted) abandoned.complete();
        });
        expect(
          (await customCloud.openOptionsFor(
            stream2.uri,
            abandoned: abandoned.future,
          ))?.format,
          'flac',
        );
        // Cached head expired before gapless advance; upstream still serves the
        // 64-byte head on refetch, then fails on subsequent ranges.
        customCloud.lookup(stream2.uri.toString())!.releaseHead();
        failAfterHead = true;

        final h = await Harness.create(
          tracks: 0,
          remoteTracks: 0,
          remote: customCloud,
          wrapResolver: (_) => customResolver,
        );
        addTearDown(h.close);
        final hDav = await addSource(
          h.db,
          kind: SourceKind.webdav,
          name: 'Apache NAS',
          root: 'https://secret-cloud.internal:8443/music',
        );
        final q1 = TrackId(await addTrack(h.db, hDav, locator: 'head1.flac'));
        final q2 = TrackId(await addTrack(h.db, hDav, locator: 'head2.flac'));
        expect(q1, t1);
        expect(q2, t2);
        await h.c.playTracks(
          [q1, q2],
          startIndex: 0,
          shuffle: false,
          context: ctx,
        );
        await h.settle();
        h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 75)));
        await h.settle();
        h.engine.emit(
          EngineAdvanced(h.engine.nexts.where((n) => n != null).last!.token),
        );
        await h.settle();
        expect(h.c.queueState.current, 1);

        // First GET refetches the 64-byte head (marking fed=true), then cuts on
        // byte 64+ after demandBudget without any EngineLoaded or EngineFailed.
        try {
          await _fetch(stream2.uri);
        } on Object {
          // Body cut closes the socket short after demandBudget.
        }
        await until(
          () async =>
              (await customCloud.failureOf(stream2.uri))?.kind ==
              RemoteFailureKind.busy,
          timeout: const Duration(seconds: 2),
          what: 'busy failure recorded after partial head cut',
        );
        expect(customCloud.lookup(stream2.uri.toString())!.fed, isTrue);

        // Controller pauses promptly with PausedSourceBusy (same bound as 0-byte).
        await h.advanceStall(const Duration(seconds: 1));
        expect(h.c.intent, PlayIntent.paused);
        expect(h.c.queueState.current, 1);
        final paused = h.notices.whereType<PausedSourceBusy>().toList();
        expect(paused, hasLength(1));
        expect(paused.single.sourceName, 'Apache NAS');
      },
    );
  }

  test('loaded cloud track preserves buffered playback and recovery after mid-song cut, and EngineLoaded beats pending unopened check', () async {
    final customCloud = CloudRemotePlayback(
      db: db,
      sessions: sessions,
      networkCost: network,
      limits: const ProxyLimits(
        chunkBytes: 1024,
        readBytes: 512,
        markerScan: 64,
        minChunkProgress: 1,
        chunkHeadDeadline: Duration(milliseconds: 35),
        demandBudget: Duration(milliseconds: 100),
        reconnectDelay: Duration(milliseconds: 10),
        reconnectDelayCap: Duration(milliseconds: 20),
      ),
    );
    addTearDown(customCloud.close);
    final customResolver = LocalPlayableResolver(
      db,
      remote: RoutedRemotePlayback(
        plugin: const NoRemotePlayback(),
        cloud: customCloud,
      ),
    );

    final flacBytes = Uint8List.fromList([
      ...'fLaC'.codeUnits,
      ...List.filled(256, 0x66),
    ]);
    var failAfterHead = false;
    Completer<void>? retryGate;
    providers['webdav:dav-user'] = _FakeCloudProvider((
      locator,
      start,
      end,
      cancel,
    ) async {
      final gate = retryGate;
      if (gate != null) {
        await gate.future;
      }
      if (!failAfterHead || start == 0) {
        final to = end != null && end < flacBytes.length
            ? end
            : flacBytes.length - 1;
        final slice = start == 0
            ? flacBytes.sublist(0, 64)
            : flacBytes.sublist(start, to + 1);
        return Ok(
          SourceStreamResponse(
            status: 206,
            headers: {
              'content-range':
                  'bytes $start-${start + slice.length - 1}/${flacBytes.length}',
              'content-length': '${slice.length}',
            },
            body: Stream.value(slice),
            close: () {},
          ),
        );
      }
      return const Err(SourceError(SourceErrorKind.unreachable));
    });

    final dav = await addCloudAccount(
      kind: SourceKind.webdav,
      name: 'Apache NAS',
      user: 'dav-user',
    );
    final t1 = TrackId(await addTrack(db, dav.id, locator: 'rec1.flac'));
    final t2 = TrackId(await addTrack(db, dav.id, locator: 'rec2.flac'));
    final resolved = await customResolver.resolve([t1, t2]);
    final stream1 = resolved[t1]! as RemoteStream;

    final abandoned = Completer<void>();
    addTearDown(() {
      if (!abandoned.isCompleted) abandoned.complete();
    });
    expect(
      (await customCloud.openOptionsFor(
        stream1.uri,
        abandoned: abandoned.future,
      ))?.format,
      'flac',
    );
    customCloud.lookup(stream1.uri.toString())!.releaseHead();
    failAfterHead = true;

    final h = await Harness.create(
      tracks: 0,
      remoteTracks: 0,
      remote: customCloud,
      wrapResolver: (_) => customResolver,
    );
    addTearDown(h.close);
    final hDav = await addSource(
      h.db,
      kind: SourceKind.webdav,
      name: 'Apache NAS',
      root: 'https://secret-cloud.internal:8443/music',
    );
    final q1 = TrackId(await addTrack(h.db, hDav, locator: 'rec1.flac'));
    final q2 = TrackId(await addTrack(h.db, hDav, locator: 'rec2.flac'));
    expect(q1, t1);
    expect(q2, t2);

    await h.c.playTracks([q1, q2], startIndex: 0, shuffle: false, context: ctx);
    await h.settle();

    // Cause a partial-head cut while unopened.
    try {
      await _fetch(stream1.uri);
    } on Object {
      // Body cut closes short after demandBudget.
    }
    await until(
      () async =>
          (await customCloud.failureOf(stream1.uri))?.kind ==
          RemoteFailureKind.busy,
      timeout: const Duration(seconds: 2),
      what: 'busy cut recorded',
    );

    // 1a. A user next() queued ahead of the unopened check wins and does not pause.
    final nextCmd = h.c.next();
    h.stallMs += 1000;
    h.stallTicker.fire();
    await nextCmd;
    await h.settle();
    expect(h.c.queueState.current, 1);
    expect(h.c.intent, PlayIntent.playing);
    expect(h.notices, isEmpty);

    // Go back to q1 (still carrying the recorded cut for stream1) and load it.
    await h.c.previous();
    await h.settle();
    expect(h.c.queueState.current, 0);

    // 1b. Queue EngineLoaded ahead of a queued unopened check while still
    // unopened: the check runs after EngineLoaded and must see _loadedOk.
    final chainGate = Completer<void>();
    addTearDown(() {
      if (!chainGate.isCompleted) chainGate.complete();
    });
    h.engine.volumeGate = chainGate.future;
    final volCmd = h.c.setVolume(80);
    await pumpEventQueue();
    h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 120)));
    await pumpEventQueue();
    h.stallMs += 1000;
    h.stallTicker.fire();
    h.engine.volumeGate = null;
    chainGate.complete();
    await volCmd;
    await h.settle();
    expect(h.c.intent, PlayIntent.playing);
    expect(h.notices, isEmpty);

    // 2. While loaded and buffered audio keeps advancing, the recorded cut does
    // not pause playback; when upstream recovers, stream1 can still serve.
    for (var s = 1; s <= 6; s++) {
      h.engine.tickPosition(Duration(seconds: s));
      await h.advanceStall(const Duration(seconds: 1));
    }
    expect(h.c.intent, PlayIntent.playing);
    expect(h.notices, isEmpty);
    expect(await customCloud.canServe(stream1.uri.toString()), isTrue);

    failAfterHead = false;
    final recovered = await _fetch(stream1.uri, range: 'bytes=64-127');
    expect(recovered.status, 206);
    expect(await customCloud.failureOf(stream1.uri), isNull);

    // 3. After a new open starts on retry, a prior episode's failure is cleared
    // before the new open finishes so the unopened watch does not trip early.
    failAfterHead = true;
    try {
      await _fetch(stream1.uri, range: 'bytes=128-255');
    } on Object {
      // Mid-song cut.
    }
    await until(
      () async =>
          (await customCloud.failureOf(stream1.uri))?.kind ==
          RemoteFailureKind.busy,
      timeout: const Duration(seconds: 2),
      what: 'mid-song busy cut recorded',
    );
    // Stall for 5 s at 6 s -> pauses at furthest position (6 s), not 0:00.
    await h.advanceStall(const Duration(seconds: 5));
    expect(h.c.intent, PlayIntent.paused);
    expect(h.notices.whereType<PausedSourceBusy>(), hasLength(1));
    expect(h.settings.read(positionMsSetting.key), 6000);

    // Abandon previous playthrough, then start a retry open that stays in flight.
    abandoned.complete();
    await pumpEventQueue();
    final gate = Completer<void>();
    retryGate = gate;
    addTearDown(() {
      if (!gate.isCompleted) gate.complete();
    });
    final retryAbandoned = Completer<void>();
    addTearDown(() {
      if (!retryAbandoned.isCompleted) retryAbandoned.complete();
    });
    final retryOpen = customCloud.openOptionsFor(
      stream1.uri,
      abandoned: retryAbandoned.future,
    );
    await pumpEventQueue();
    expect(await customCloud.failureOf(stream1.uri), isNull);
    failAfterHead = false;
    gate.complete();
    expect((await retryOpen)?.format, 'flac');
  });

  test('joining an in-flight prepared open clears stale failure memory before the open completes', () async {
    final flacBytes = Uint8List.fromList([
      ...'fLaC'.codeUnits,
      ...List.filled(256, 0x66),
    ]);
    var failOpen = true;
    Completer<void>? openGate;
    providers['webdav:dav-user'] = _FakeCloudProvider((
      locator,
      start,
      end,
      cancel,
    ) async {
      final gate = openGate;
      if (gate != null) await gate.future;
      if (failOpen) {
        return const Err(SourceError(SourceErrorKind.unreachable));
      }
      final to = end != null && end < flacBytes.length
          ? end
          : flacBytes.length - 1;
      final slice = flacBytes.sublist(start, to + 1);
      return Ok(
        SourceStreamResponse(
          status: 206,
          headers: {
            'content-range':
                'bytes $start-${start + slice.length - 1}/${flacBytes.length}',
            'content-length': '${slice.length}',
          },
          body: Stream.value(slice),
          close: () {},
        ),
      );
    });

    final dav = await addCloudAccount(
      kind: SourceKind.webdav,
      name: 'Apache NAS',
      user: 'dav-user',
    );
    final t1 = TrackId(await addTrack(db, dav.id, locator: 'prep.flac'));
    final resolved = await resolver.resolve([t1]);
    final stream1 = resolved[t1]! as RemoteStream;

    // Record a failure from an earlier episode (lower seq).
    final firstAbandoned = Completer<void>();
    addTearDown(() {
      if (!firstAbandoned.isCompleted) firstAbandoned.complete();
    });
    expect(
      await cloud.openOptionsFor(stream1.uri, abandoned: firstAbandoned.future),
      isNull,
    );
    expect((await cloud.failureOf(stream1.uri))?.kind, RemoteFailureKind.busy);

    // Start a gated prepared open: prepare alone must not clear the prior failure.
    failOpen = false;
    final gate = Completer<void>();
    openGate = gate;
    addTearDown(() {
      if (!gate.isCompleted) gate.complete();
    });
    cloud.prepare(stream1.uri);
    await pumpEventQueue();
    expect(cloud.openPlaythroughs, 1);
    expect((await cloud.failureOf(stream1.uri))?.kind, RemoteFailureKind.busy);

    // Joining the in-flight prepared playthrough clears the stale failure
    // immediately while the prepared open is still waiting on the gate.
    final joinAbandoned = Completer<void>();
    addTearDown(() {
      if (!joinAbandoned.isCompleted) joinAbandoned.complete();
    });
    final joined = cloud.openOptionsFor(
      stream1.uri,
      abandoned: joinAbandoned.future,
    );
    await pumpEventQueue();
    expect(await cloud.failureOf(stream1.uri), isNull);

    gate.complete();
    expect((await joined)?.format, 'flac');
  });

  test(
    'urlFor uses supplied trackId in memory without querying tracks table',
    () async {
      final sub = await addCloudAccount(
        kind: SourceKind.subsonic,
        name: 'Navidrome',
        user: 'sub-user',
      );
      await sessions.ready;
      // Pass a trackId that does not exist in DB: if urlFor queried DB it would return Unplayable.
      final playable = await cloud.urlFor(
        RemoteTrackRef(
          sourceId: sub.id,
          origin: CloudOrigin(sub.uid, kind: SourceKind.subsonic),
          account: 'sub-user',
          locator: 'nonexistent-locator',
          durationMs: 120000,
          trackId: 98765,
        ),
      );
      expect(playable, isA<RemoteStream>());
      final stream = playable as RemoteStream;
      expect(stream.uri.pathSegments[3], '98765');
    },
  );

  test('Subsonic stream error 70 marks track cloud_gone in DB while keeping it in Library', () async {
    final sub = await addCloudAccount(
      kind: SourceKind.subsonic,
      name: 'Navidrome',
      user: 'sub-gone',
    );
    final dav = await addCloudAccount(
      kind: SourceKind.webdav,
      name: 'WebDAV',
      user: 'dav-404',
    );
    final subTrack = TrackId(
      await addTrack(
        db,
        sub.id,
        locator: 'old-song-id',
        status: TrackStatus.remote,
      ),
    );
    await (db.update(db.tracks)..where((t) => t.id.equals(subTrack.value)))
        .write(const TracksCompanion(inLibrary: Value(1)));
    final davTrack = TrackId(
      await addTrack(
        db,
        dav.id,
        locator: 'missing.flac',
        status: TrackStatus.remote,
      ),
    );

    var subCalls = 0;
    providers['subsonic:sub-gone'] = _FakeCloudProvider((_, _, _, _) async {
      subCalls++;
      return const Err(
        SourceError(SourceErrorKind.notFound, statusCode: 70, trackGone: true),
      );
    });
    providers['webdav:dav-404'] = _FakeCloudProvider(
      (_, _, _, _) async =>
          const Err(SourceError(SourceErrorKind.notFound, statusCode: 404)),
    );

    final resolved = await resolver.resolve([subTrack, davTrack]);
    final subStream = resolved[subTrack]! as RemoteStream;
    final davStream = resolved[davTrack]! as RemoteStream;

    final abandoned = Completer<void>();
    addTearDown(() {
      if (!abandoned.isCompleted) abandoned.complete();
    });

    // Subsonic error 70 returns OpenFailed, records RemoteFailureCause.gone,
    // and persists scan_error = 'cloud_gone' while keeping in_library = 1.
    expect(
      await cloud.openOptionsFor(subStream.uri, abandoned: abandoned.future),
      isNull,
    );
    final subFailure = await cloud.failureOf(subStream.uri);
    expect(subFailure?.kind, RemoteFailureKind.track);
    expect(subFailure?.cause, RemoteFailureCause.gone);
    expect(subCalls, 1);

    final subRow = await (db.select(
      db.tracks,
    )..where((t) => t.id.equals(subTrack.value))).getSingle();
    expect(subRow.scanError, 'cloud_gone');
    expect(subRow.inLibrary, 1);
    expect(subRow.status, TrackStatus.remote);

    // Next resolve treats it as Unplayable(missing) with the account origin.
    expect(
      (await resolver.resolve([subTrack]))[subTrack],
      Unplayable(
        UnplayableReason.missing,
        origin: CloudOrigin(sub.uid, kind: SourceKind.subsonic),
      ),
    );
    expect(subCalls, 1);

    // WebDAV 404 does not mark the track as Subsonic cloud_gone.
    expect(
      await cloud.openOptionsFor(davStream.uri, abandoned: abandoned.future),
      isNull,
    );
    final davRow = await (db.select(
      db.tracks,
    )..where((t) => t.id.equals(davTrack.value))).getSingle();
    expect(davRow.scanError, isNull);
  });

  test(
    'mid-stream Subsonic error 70 through connectionFor marks track cloud_gone',
    () async {
      final sub = await addCloudAccount(
        kind: SourceKind.subsonic,
        name: 'Navidrome',
        user: 'sub-mid-gone',
      );
      final audio = mp3Stream(4096);
      final track = TrackId(
        await addTrack(
          db,
          sub.id,
          locator: 'mid-gone-song',
          status: TrackStatus.remote,
        ),
      );
      await (db.update(
        db.tracks,
      )..where((t) => t.id.equals(track.value))).write(
        TracksCompanion(
          inLibrary: const Value(1),
          sizeBytes: Value(audio.length),
        ),
      );

      var openCount = 0;
      providers['subsonic:sub-mid-gone'] = _FakeCloudProvider((
        locator,
        start,
        end,
        cancel,
      ) async {
        openCount++;
        if (openCount == 1) {
          final sliceEnd = (end != null && end < audio.length)
              ? end
              : audio.length - 1;
          final slice = audio.sublist(start, sliceEnd + 1);
          return Ok(
            SourceStreamResponse(
              status: 206,
              headers: {
                'content-type': 'audio/mpeg',
                'content-range': 'bytes $start-$sliceEnd/${audio.length}',
                'content-length': '${slice.length}',
              },
              body: Stream.value(slice),
              close: () {},
            ),
          );
        }
        return const Err(
          SourceError(
            SourceErrorKind.notFound,
            statusCode: 70,
            trackGone: true,
          ),
        );
      });

      final stream = (await resolver.resolve([track]))[track]! as RemoteStream;
      final abandoned = Completer<void>();
      addTearDown(() {
        if (!abandoned.isCompleted) abandoned.complete();
      });
      final options = await cloud.openOptionsFor(
        stream.uri,
        abandoned: abandoned.future,
      );
      expect(options?.format, 'mp3');

      final playthrough = cloud.lookup(canonicalCloudProxyUrl(stream.uri)!);
      expect(playthrough, isNotNull);
      final conn = cloud.connectionFor(playthrough!);
      expect(conn, isNotNull);

      final second = await conn!.opener.open(
        conn.target,
        2048,
        audio.length - 1,
        cancel: CancelToken(),
        deadline: const Duration(seconds: 5),
      );
      expect(second, isA<Err<ChunkResult, RemoteFailure?>>());
      await until(
        () async =>
            (await (db.select(
              db.tracks,
            )..where((t) => t.id.equals(track.value))).getSingle()).scanError ==
            'cloud_gone',
        what: 'mid-stream error 70 persists cloud_gone',
      );
      final row = await (db.select(
        db.tracks,
      )..where((t) => t.id.equals(track.value))).getSingle();
      expect(row.scanError, 'cloud_gone');
      expect(row.inLibrary, 1);
    },
  );

  test(
    '_markCloudGone enforces live Subsonic kind, uid, and locator guards',
    () async {
      final sub = await addCloudAccount(
        kind: SourceKind.subsonic,
        name: 'Navidrome',
        user: 'sub-guard',
      );
      final dav = await addCloudAccount(
        kind: SourceKind.webdav,
        name: 'NAS',
        user: 'dav-guard',
      );
      final subId = await addTrack(
        db,
        sub.id,
        locator: 'sub-loc',
        status: TrackStatus.remote,
      );
      final davId = await addTrack(
        db,
        dav.id,
        locator: 'dav-loc',
        status: TrackStatus.remote,
      );

      // The guard asks the sessions what each account can do.
      await until(
        () async =>
            sessions.live(sub.uid) != null && sessions.live(dav.uid) != null,
      );

      // WebDAV row must never be marked cloud_gone even when called directly.
      await cloud.markCloudGoneForTest(dav.uid, davId, 'dav-loc');
      expect(
        (await (db.select(
          db.tracks,
        )..where((t) => t.id.equals(davId))).getSingle()).scanError,
        isNull,
      );

      // Wrong locator or wrong uid on Subsonic must not mark the row.
      await cloud.markCloudGoneForTest(sub.uid, subId, 'wrong-loc');
      await cloud.markCloudGoneForTest(dav.uid, subId, 'sub-loc');
      expect(
        (await (db.select(
          db.tracks,
        )..where((t) => t.id.equals(subId))).getSingle()).scanError,
        isNull,
      );

      // Matching Subsonic uid + locator marks the row cloud_gone.
      await cloud.markCloudGoneForTest(sub.uid, subId, 'sub-loc');
      expect(
        (await (db.select(
          db.tracks,
        )..where((t) => t.id.equals(subId))).getSingle()).scanError,
        'cloud_gone',
      );
    },
  );

  test('MediaKitEngine with androidRemoteCache persists cloud_gone and groups two consecutive Subsonic error 70 skips', () async {
    final sub = await addCloudAccount(
      kind: SourceKind.subsonic,
      name: 'Navidrome',
      user: 'sub-e2e-gone',
    );
    final oggBytes = Uint8List.fromList([
      ...'OggS'.codeUnits,
      for (var i = 4; i < 1200; i++) (i * 5) % 251,
    ]);
    final t0 = TrackId(
      await addTrack(
        db,
        sub.id,
        locator: 'gone-m4a',
        title: 'Moon (m4a)',
        status: TrackStatus.remote,
      ),
    );
    final t1 = TrackId(
      await addTrack(
        db,
        sub.id,
        locator: 'gone-opus',
        title: 'Moon (opus)',
        status: TrackStatus.remote,
      ),
    );
    final t2 = TrackId(
      await addTrack(
        db,
        sub.id,
        locator: 'ok-ogg',
        title: 'Moon (ogg)',
        status: TrackStatus.remote,
      ),
    );
    for (final id in [t0, t1, t2]) {
      await (db.update(db.tracks)..where((t) => t.id.equals(id.value))).write(
        const TracksCompanion(inLibrary: Value(1)),
      );
    }

    final openedLocators = <String>[];
    providers['subsonic:sub-e2e-gone'] = _FakeCloudProvider((
      locator,
      start,
      end,
      cancel,
    ) async {
      openedLocators.add(locator);
      if (locator == 'ok-ogg') {
        return Ok(
          SourceStreamResponse(
            status: 200,
            headers: {'content-length': '${oggBytes.length}'},
            body: Stream.value(oggBytes),
            close: () {},
          ),
        );
      }
      return const Err(
        SourceError(SourceErrorKind.notFound, statusCode: 70, trackGone: true),
      );
    });

    final routed = RoutedRemotePlayback(
      plugin: const NoRemotePlayback(),
      cloud: cloud,
    );
    final mpv = _ScriptedMpv();
    final engine = MediaKitEngine(
      mpv: mpv,
      remote: routed,
      remoteCache: androidRemoteCache,
      coordinator: RemoteOpenCoordinator(
        routed.openOptionsFor,
        grace: Duration.zero,
      ),
    );
    final controller = PlayerController(
      repo: QueueRepository(db),
      resolver: LocalPlayableResolver(db, remote: routed),
      settings: MemorySettingsStore(),
      engineFactory: () => engine,
      focus: FakeFocus(),
      titles: DbTrackTitleLookup(db),
      listens: ListenRecorder(
        writer: PlayLogWriter(db),
        deviceId: () => 'test-device',
      ),
      remote: routed,
    );
    final notices = <PlaybackNotice>[];
    final subNotice = controller.notices.listen(notices.add);
    addTearDown(() async {
      await subNotice.cancel();
      await controller.dispose();
    });

    // A list nobody asked a song of: the gone ones are skipped, not stopped on.
    await controller.playTracksForTool([t0, t1, t2], contextLabel: 'test');
    await until(
      () =>
          controller.queueState.current == 2 &&
          mpv.loads.isNotEmpty &&
          notices.whereType<TrackFailed>().length >= 2,
      timeout: const Duration(seconds: 5),
      what: 'two gone tracks skipped and third track loaded via MediaKitEngine',
    );

    final failed = notices.whereType<TrackFailed>().toList();
    expect(failed, hasLength(2));
    expect(failed.first.title, 'Moon (m4a)');
    expect(failed.first.sourceName, 'Navidrome');
    expect(failed.first.cause, RemoteFailureCause.gone);
    expect(failed.first.count, 1);
    expect(failed.last.title, 'Moon (m4a)');
    expect(failed.last.sourceName, 'Navidrome');
    expect(failed.last.cause, RemoteFailureCause.gone);
    expect(failed.last.count, 2);
    expect(openedLocators, ['gone-m4a', 'gone-opus', 'ok-ogg']);

    final rows = {
      for (final r in await db.select(db.tracks).get()) r.locator: r,
    };
    expect(rows['gone-m4a']!.scanError, 'cloud_gone');
    expect(rows['gone-m4a']!.inLibrary, 1);
    expect(rows['gone-opus']!.scanError, 'cloud_gone');
    expect(rows['gone-opus']!.inLibrary, 1);
    expect(rows['ok-ogg']!.scanError, isNull);

    // Re-resolving either gone row makes no further upstream stream calls.
    final again = await resolver.resolve([t0, t1]);
    expect(
      again[t0],
      Unplayable(
        UnplayableReason.missing,
        origin: CloudOrigin(sub.uid, kind: SourceKind.subsonic),
      ),
    );
    expect(
      again[t1],
      Unplayable(
        UnplayableReason.missing,
        origin: CloudOrigin(sub.uid, kind: SourceKind.subsonic),
      ),
    );
    expect(openedLocators, ['gone-m4a', 'gone-opus', 'ok-ogg']);
  });

  test('a new range is served while two left connections still wait', () async {
    final bytes = Uint8List.fromList([
      ...'fLaC'.codeUnits,
      for (var i = 4; i < 2500; i++) i % 251,
    ]);
    final held = Completer<void>();
    addTearDown(() {
      if (!held.isCompleted) held.complete();
    });
    providers['webdav:dav-user'] = _FakeCloudProvider((_, start, end, _) async {
      if (start > 0) await held.future;
      final to = end != null && end < bytes.length ? end : bytes.length - 1;
      final slice = bytes.sublist(start, to + 1);
      return Ok(
        SourceStreamResponse(
          status: 206,
          headers: {
            'content-range': 'bytes $start-$to/${bytes.length}',
            'content-length': '${slice.length}',
          },
          body: Stream.value(slice),
          close: () {},
        ),
      );
    });
    final dav = await addCloudAccount(
      kind: SourceKind.webdav,
      name: 'Nextcloud',
      user: 'dav-user',
    );
    final id = TrackId(await addTrack(db, dav.id, locator: 'a.flac'));
    final uri = ((await resolver.resolve([id]))[id]! as RemoteStream).uri;
    final abandoned = Completer<void>();
    addTearDown(abandoned.complete);
    expect(
      await cloud.openOptionsFor(uri, abandoned: abandoned.future),
      isNotNull,
    );

    for (var n = 1; n <= 2; n++) {
      final socket = await Socket.connect(uri.host, uri.port);
      socket.write(
        'GET ${uri.path} HTTP/1.1\r\n'
        'Host: ${uri.host}:${uri.port}\r\n'
        'Range: bytes=2000-\r\n\r\n',
      );
      await socket.flush();
      await until(() => cloud.handler.openBodies == n);
      socket.destroy();
    }

    final third = _fetch(uri, range: 'bytes=2000-');
    // A refusal comes at once; a served range may wait for the upstream.
    final early = await Future.any<int?>([
      third.then((r) => r.status),
      // reuse-ok: test-real-sleep: still-true: no 503 has come after a real wait
      Future<int?>.delayed(const Duration(milliseconds: 300), () => null),
    ]);
    expect(early, isNot(503));
    held.complete();
    final answer = await third;
    expect(answer.status, 206);
    expect(answer.body, bytes.sublist(2000));
  });
}

class _ScriptedMpv implements MpvConsole {
  final commands = <List<String>>[];
  final props = <String, String>{'keep-open': 'yes'};
  final ids = <int>[];
  int playingPos = -1;
  bool idle = true;
  bool eofReached = false;
  int _nextId = 10;

  List<List<String>> get loads =>
      commands.where((c) => c.first == 'loadfile').toList();

  @override
  Future<void> command(List<String> args) async {
    commands.add(args);
    switch (args) {
      case ['loadfile', _, 'replace']:
        ids
          ..clear()
          ..add(_nextId++);
        playingPos = 0;
        idle = false;
        eofReached = false;
      case ['loadfile', _, 'append']:
        ids.add(_nextId++);
      case ['playlist-remove', final i]:
        final idx = int.parse(i);
        ids.removeAt(idx);
        if (idx < playingPos) playingPos--;
      case ['stop']:
        ids.clear();
        playingPos = -1;
        idle = true;
    }
  }

  @override
  Future<String> get(String name) async {
    switch (name) {
      case 'playlist-playing-pos':
        return '$playingPos';
      case 'playlist-count':
        return '${ids.length}';
      case 'idle-active':
        return idle ? 'yes' : 'no';
      case 'eof-reached':
        return eofReached ? 'yes' : 'no';
      case 'duration':
        return '180.0';
      case 'file-local-options/demuxer-lavf-o':
        return (props[name] ?? '').replaceAll('[', '').replaceAll(']', '');
    }
    final m = RegExp(r'^playlist/(\d+)/id$').firstMatch(name);
    if (m != null) {
      final i = int.parse(m.group(1)!);
      if (i < 0 || i >= ids.length) throw StateError('out of range: $i');
      return '${ids[i]}';
    }
    final v = props[name];
    if (v == null) throw StateError('unavailable: $name');
    return v;
  }

  @override
  Future<void> set(String name, String value) async {
    props[name] = value;
  }
}
