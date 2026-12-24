import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/cloud/cloud_credentials.dart';
import 'package:hilody/src/library/data/cloud/playback/cloud_account_sessions.dart';
import 'package:hilody/src/library/data/cloud/playback/cloud_remote_playback.dart';
import 'package:hilody/src/library/data/cloud/subsonic/subsonic_cover_import.dart';
import 'package:hilody/src/library/data/cloud/subsonic/subsonic_song_refresh.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/cloud/cloud_play_touch.dart';
import 'package:hilody/src/library/state/info/song_details_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/playback/data/routed_remote_playback.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/remote_origin.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/player_ready.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_auth.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_client.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_provider.dart';
import 'package:hilody_source_api/net.dart';
import 'package:logging/logging.dart';

import '../../../database/support/test_db.dart';
import '../../../online/proxy/support/sniff_bytes.dart';
import '../../../playback/support/controller_harness.dart';
import '../../../support/async_settle.dart';
import '../../../support/memory_settings_store.dart';
import '../../../support/test_app_paths.dart';

import 'package:hilody/src/platform/state/settings_providers.dart';

import '../../../support/test_cloud_connections.dart';

Future<int> _insertSource(
  AppDatabase db, {
  required String uid,
  required String kind,
  required String name,
  required String root,
  String? account,
  String configJson = '{}',
  int? deletedAt,
}) async {
  final sourceId = await db
      .into(db.sources)
      .insert(
        SourcesCompanion.insert(
          uid: uid,
          kind: kind,
          name: name,
          root: Value(root),
          account: Value(account),
          configJson: Value(configJson),
          deletedAt: Value(deletedAt),
          addedAt: 1,
          updatedAt: 1,
        ),
      );
  await db
      .into(db.sourceMounts)
      .insert(
        SourceMountsCompanion.insert(
          sourceId: Value(sourceId),
          root: Value(root),
          addedAt: 1,
        ),
      );
  return sourceId;
}

Future<int> _insertTrack(
  AppDatabase db, {
  required int sourceId,
  required String uid,
  required String locator,
  required String title,
  String status = TrackStatus.remote,
  String relPath = '',
  int? sizeBytes,
}) => db
    .into(db.tracks)
    .insert(
      TracksCompanion.insert(
        uid: uid,
        sourceId: sourceId,
        locator: locator,
        relPath: relPath,
        title: title,
        status: Value(status),
        sizeBytes: Value(sizeBytes),
        inLibrary: const Value(1),
        addedAt: 1,
        updatedAt: 1,
      ),
    );

void main() {
  test('touch is updated per opened cloud play and throttled to once per minute per account', () async {
    final db = openTestDb();
    addTearDown(db.close);

    final subId = await _insertSource(
      db,
      uid: 'src:sub-1',
      kind: SourceKind.subsonic,
      name: 'Navidrome',
      root: 'https://nav.example/',
      account: 'alice',
    );
    final davId = await _insertSource(
      db,
      uid: 'src:dav-1',
      kind: SourceKind.webdav,
      name: 'Nextcloud',
      root: 'https://dav.example/',
      account: 'bob',
    );
    final localId = await _insertSource(
      db,
      uid: 'src:local-1',
      kind: SourceKind.local,
      name: 'Music',
      root: '/music',
    );
    final subTrack1 = await _insertTrack(
      db,
      sourceId: subId,
      uid: 'trk:sub-1',
      locator: 'song-1',
      title: 'One',
    );
    final subTrack2 = await _insertTrack(
      db,
      sourceId: subId,
      uid: 'trk:sub-2',
      locator: 'song-2',
      title: 'Two',
    );
    final davTrack = await _insertTrack(
      db,
      sourceId: davId,
      uid: 'trk:dav-1',
      locator: 'a.flac',
      relPath: 'a.flac',
      title: 'Dav Song',
      status: TrackStatus.present,
    );
    final localTrack = await _insertTrack(
      db,
      sourceId: localId,
      uid: 'trk:loc-1',
      locator: 'local.mp3',
      relPath: 'local.mp3',
      title: 'Local',
      status: TrackStatus.present,
    );

    var clock = DateTime.utc(2026, 12, 17, 12, 0, 0);
    final touched = <String>[];
    final refreshed = <int>[];
    final touch = CloudPlayTouch(
      traitsOf: testTraitsOf,
      db: db,
      touchAccount: (uid) async => touched.add(uid),
      refreshSubsonic: (id) async => refreshed.add(id),
      isAccountReady: (_) => true,
      now: () => clock,
    );

    // Null (idle / paused / still opening) does not touch or refresh.
    touch.onOpenedPlaying(null);
    await pumpEventQueue();
    expect(touched, isEmpty);
    expect(refreshed, isEmpty);

    // Opened playback touches and schedules Subsonic refresh.
    touch.onOpenedPlaying((entryId: 1, trackId: TrackId(subTrack1), loadId: 1));
    await until(
      () => touched.length == 1 && refreshed.length == 1,
      what: 'first play touch and refresh',
    );
    expect(touched, ['src:sub-1']);
    expect(refreshed, [subTrack1]);

    // Same entry/load repeated is deduplicated.
    clock = clock.add(const Duration(seconds: 70));
    touch.onOpenedPlaying((entryId: 1, trackId: TrackId(subTrack1), loadId: 1));
    await pumpEventQueue();
    expect(touched, ['src:sub-1']);

    // Different track on same account within 1 minute skips touch, refreshes new track.
    clock = DateTime.utc(2026, 12, 17, 12, 0, 30);
    touch.onOpenedPlaying((entryId: 2, trackId: TrackId(subTrack2), loadId: 2));
    await until(() => refreshed.length == 2, what: 'second track refresh');
    expect(touched, ['src:sub-1']);
    expect(refreshed, [subTrack1, subTrack2]);

    // WebDAV account touches independently and never triggers Subsonic refresh.
    touch.onOpenedPlaying((entryId: 3, trackId: TrackId(davTrack), loadId: 3));
    await until(() => touched.length == 2, what: 'webdav touch');
    expect(touched, ['src:sub-1', 'src:dav-1']);
    expect(refreshed, [subTrack1, subTrack2]);

    // Local track neither touches nor refreshes.
    touch.onOpenedPlaying((
      entryId: 4,
      trackId: TrackId(localTrack),
      loadId: 4,
    ));
    await pumpEventQueue();
    expect(touched, ['src:sub-1', 'src:dav-1']);
    expect(refreshed, [subTrack1, subTrack2]);

    // After 1 minute (past both touchThrottle and refreshThrottle), replaying
    // subTrack1 in a new entry touches and refreshes again.
    clock = DateTime.utc(2026, 12, 17, 12, 1, 1);
    touch.onOpenedPlaying((entryId: 5, trackId: TrackId(subTrack1), loadId: 5));
    await until(
      () => touched.length == 3 && refreshed.length == 3,
      what: 'replay touch and refresh after throttle',
    );
    expect(touched, ['src:sub-1', 'src:dav-1', 'src:sub-1']);
    expect(refreshed, [subTrack1, subTrack2, subTrack1]);
  });

  test('play-touch waits for engine load (ignores focus denial and failed/delayed opens) and touches consecutive copies', () async {
    late int subId;
    late TrackId subTrack;
    final port = _StaticCloudPort();
    final h = await Harness.create(
      tracks: 0,
      remote: port,
      prepare: (h) async {
        subId = await _insertSource(
          h.db,
          uid: 'src:sub-ctrl',
          kind: SourceKind.subsonic,
          name: 'Navidrome',
          root: 'https://nav.example/',
          account: 'alice',
        );
        subTrack = TrackId(
          await _insertTrack(
            h.db,
            sourceId: subId,
            uid: 'trk:sub-ctrl-1',
            locator: 'song-ctrl-1',
            title: 'Ctrl Song',
          ),
        );
      },
    );
    addTearDown(h.close);

    var clock = DateTime.utc(2026, 12, 17, 12, 0, 0);
    final touched = <String>[];
    final refreshed = <int>[];
    final touch = CloudPlayTouch(
      traitsOf: testTraitsOf,
      db: h.db,
      touchAccount: (uid) async => touched.add(uid),
      refreshSubsonic: (id) async => refreshed.add(id),
      isAccountReady: (_) => true,
      now: () => clock,
    );
    addTearDown(touch.dispose);
    final sub = h.c.openedPlaying.listen(touch.onOpenedPlaying);
    addTearDown(sub.cancel);

    // 1. Focus denied: NowPlaying publishes playing intent before reconcile,
    //    then reconcile pauses. Neither touch nor refresh may fire.
    h.focus.grant = false;
    await h.c.playTracks([subTrack], context: ctx);
    await h.settle();
    await pumpEventQueue();
    expect(touched, isEmpty);
    expect(refreshed, isEmpty);

    // 2. Open in flight / failed: while engine load has not emitted EngineLoaded,
    //    nothing fires; an EngineFailed leaves touch and refresh untouched.
    h.focus.grant = true;
    await h.c.playTracks([subTrack], context: ctx);
    await h.settle();
    await pumpEventQueue();
    expect(h.engine.loads, hasLength(1));
    expect(touched, isEmpty);
    expect(refreshed, isEmpty);

    final failedToken = h.engine.loads.last.token;
    h.engine.emit(EngineFailed(failedToken, 'upstream failed'));
    await h.settle();
    await pumpEventQueue();
    expect(touched, isEmpty);
    expect(refreshed, isEmpty);

    // 3. Consecutive copies of the same track: first EngineLoaded touches & refreshes;
    //    within the refresh throttle a replay does not refetch, while after the
    //    throttle (>30 s) a new play refetches again.
    await h.c.playTracks([subTrack, subTrack], context: ctx);
    await h.settle();
    await pumpEventQueue();
    expect(touched, isEmpty);
    expect(refreshed, isEmpty);

    final firstToken = h.engine.loads.last.token;
    final secondMedia = h.engine.nexts.last!;
    h.engine.emit(EngineLoaded(firstToken, const Duration(minutes: 3)));
    await h.settle();
    await until(
      () => touched.length == 1 && refreshed.length == 1,
      what: 'first copy opened',
    );
    expect(touched, ['src:sub-ctrl']);
    expect(refreshed, [subTrack.value]);

    // Rapid replay within 30 s stays throttled.
    clock = clock.add(const Duration(seconds: 10));
    touch.onOpenedPlaying((entryId: 99, trackId: subTrack, loadId: 99));
    await pumpEventQueue();
    expect(refreshed, [subTrack.value]);

    // Advancing past both touchThrottle (60 s) and refreshThrottle (30 s)
    // triggers both touch and a fresh metadata refresh on the next play.
    clock = clock.add(const Duration(seconds: 61));
    h.engine.emit(EngineAdvanced(secondMedia.token));
    await h.settle();
    await pumpEventQueue();
    // Still not loaded yet -> no second touch before EngineLoaded.
    expect(touched, ['src:sub-ctrl']);

    h.engine.emit(EngineLoaded(secondMedia.token, const Duration(minutes: 3)));
    await h.settle();
    await until(
      () => touched.length == 2 && refreshed.length == 2,
      what: 'second consecutive copy touched and refreshed after throttle',
    );
    expect(touched, ['src:sub-ctrl', 'src:sub-ctrl']);
    expect(refreshed, [subTrack.value, subTrack.value]);
  });

  test('needsLogin Subsonic account skips refresh without consuming session throttle', () async {
    final db = openTestDb();
    addTearDown(db.close);

    final subId = await _insertSource(
      db,
      uid: 'src:sub-auth',
      kind: SourceKind.subsonic,
      name: 'Navidrome',
      root: 'https://nav.example/',
      account: 'alice',
    );
    final trackId = await _insertTrack(
      db,
      sourceId: subId,
      uid: 'trk:sub-auth',
      locator: 'song-9',
      title: 'Auth Song',
    );

    var ready = false;
    final refreshed = <int>[];
    final touch = CloudPlayTouch(
      traitsOf: testTraitsOf,
      db: db,
      touchAccount: (_) async {},
      refreshSubsonic: (id) async => refreshed.add(id),
      isAccountReady: (_) => ready,
    );

    touch.onOpenedPlaying((entryId: 1, trackId: TrackId(trackId), loadId: 1));
    await pumpEventQueue();
    expect(refreshed, isEmpty);

    // Once signed back in, opening Song Info or playing refreshes once.
    ready = true;
    touch.refreshSubsonicSong(TrackId(trackId));
    await until(() => refreshed.length == 1, what: 'refresh after sign-in');
    expect(refreshed, [trackId]);

    // Second call in same session is throttled.
    touch.refreshSubsonicSong(TrackId(trackId));
    await pumpEventQueue();
    expect(refreshed, [trackId]);
  });

  test('opening songDetailsProvider refreshes Subsonic once and shares throttle with playback', () async {
    final db = openTestDb();
    addTearDown(db.close);

    final subId = await _insertSource(
      db,
      uid: 'src:sub-info',
      kind: SourceKind.subsonic,
      name: 'Navidrome',
      root: 'https://nav.example/',
      account: 'alice',
    );
    final davId = await _insertSource(
      db,
      uid: 'src:dav-info',
      kind: SourceKind.webdav,
      name: 'WebDAV',
      root: 'https://dav.example/',
      account: 'bob',
    );
    final subTrack = await _insertTrack(
      db,
      sourceId: subId,
      uid: 'trk:sub-info',
      locator: 'song-info',
      title: 'Subsonic Info',
    );
    final davTrack = await _insertTrack(
      db,
      sourceId: davId,
      uid: 'trk:dav-info',
      locator: 'dav.flac',
      relPath: 'dav.flac',
      title: 'WebDAV Info',
      status: TrackStatus.present,
    );

    final refreshed = <int>[];
    final touch = CloudPlayTouch(
      traitsOf: testTraitsOf,
      db: db,
      touchAccount: (_) async {},
      refreshSubsonic: (id) async => refreshed.add(id),
      isAccountReady: (_) => true,
    );
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        extensionRegistryProvider.overrideWithValue(
          ExtensionRegistry()..install(const [OnlineExtension()]),
        ),
        cloudSubsonicSongRefreshProvider.overrideWithValue(
          touch.refreshSubsonicSong,
        ),
      ],
    );
    addTearDown(container.dispose);

    // Opening Song Info on WebDAV never refreshes.
    final davSub = container.listen(
      songDetailsProvider(TrackId(davTrack)),
      (_, _) {},
    );
    addTearDown(davSub.close);
    await container.read(songDetailsProvider(TrackId(davTrack)).future);
    await pumpEventQueue();
    expect(refreshed, isEmpty);

    // Opening Song Info on Subsonic refreshes once.
    final subSub = container.listen(
      songDetailsProvider(TrackId(subTrack)),
      (_, _) {},
    );
    addTearDown(subSub.close);
    await container.read(songDetailsProvider(TrackId(subTrack)).future);
    await until(
      () => refreshed.length == 1,
      what: 'song info subsonic refresh',
    );
    expect(refreshed, [subTrack]);

    // Later playing the same track shares the session throttle (no second refresh).
    touch.onOpenedPlaying((entryId: 1, trackId: TrackId(subTrack), loadId: 1));
    await pumpEventQueue();
    expect(refreshed, [subTrack]);
  });

  test('closed database lookup and disposal do not leak unhandled errors or invoke callbacks', () async {
    final prevLevel = Logger.root.level;
    Logger.root.level = Level.ALL;
    final logs = <String>[];
    final logSub = Logger.root.onRecord.listen(
      (r) => logs.add('${r.level.name} ${r.message}'),
    );
    addTearDown(() async {
      Logger.root.level = prevLevel;
      await logSub.cancel();
    });

    final db = openTestDb();
    await db.doWhenOpened((_) async {});
    await db.close();

    final errors = <Object>[];
    final touch = CloudPlayTouch(
      traitsOf: testTraitsOf,
      db: db,
      touchAccount: (_) async => fail('must not touch after failed lookup'),
      refreshSubsonic: (_) async =>
          fail('must not refresh after failed lookup'),
      isAccountReady: (_) => true,
      onError: (e, _) => errors.add(e),
    );
    touch.onOpenedPlaying(const (entryId: 1, trackId: TrackId(1), loadId: 1));
    await until(
      () => errors.isNotEmpty,
      timeout: const Duration(seconds: 2),
      what: 'closed DB lookup error reported',
    );
    expect(logs.any((m) => m.contains('cloud play lookup failed')), isTrue);

    // Disposing suppresses subsequent events.
    touch.dispose();
    touch.onOpenedPlaying(const (entryId: 2, trackId: TrackId(2), loadId: 2));
    touch.refreshSubsonicSong(const TrackId(2));
    await pumpEventQueue();
    expect(errors, hasLength(1));
  });

  test('pending play-touch and refresh callbacks failing after disposal do not invoke onError', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final subSource = await _insertSource(
      db,
      uid: 'src:sub-late',
      kind: SourceKind.subsonic,
      name: 'Sub Late',
      root: 'https://sub-late.local',
    );
    final t1 = await _insertTrack(
      db,
      sourceId: subSource,
      uid: 'trk:sub-late-1',
      locator: 's1',
      title: 'S1',
    );
    final t2 = await _insertTrack(
      db,
      sourceId: subSource,
      uid: 'trk:sub-late-2',
      locator: 's2',
      title: 'S2',
    );
    final t3 = await _insertTrack(
      db,
      sourceId: subSource,
      uid: 'trk:sub-late-3',
      locator: 's3',
      title: 'S3',
    );

    final touchGate = Completer<void>();
    final sourceErrGate = Completer<void>();
    final genericErrGate = Completer<void>();
    final errors = <Object>[];
    final touch = CloudPlayTouch(
      traitsOf: testTraitsOf,
      db: db,
      touchAccount: (_) => touchGate.future,
      refreshSubsonic: (id) {
        if (id == t2) return sourceErrGate.future;
        return genericErrGate.future;
      },
      isAccountReady: (_) => true,
      onError: (e, _) => errors.add(e),
    );

    touch.onOpenedPlaying((entryId: 1, trackId: TrackId(t1), loadId: 1));
    touch.refreshSubsonicSong(TrackId(t2), uid: 'src:sub-late');
    touch.refreshSubsonicSong(TrackId(t3), uid: 'src:sub-late');
    await pumpEventQueue();

    // Dispose while all three async callbacks are still pending.
    touch.dispose();
    touchGate.completeError(StateError('late touch failure'));
    sourceErrGate.completeError(const SourceError(SourceErrorKind.timeout));
    genericErrGate.completeError(StateError('late refresh failure'));
    await pumpEventQueue();

    expect(errors, isEmpty);

    // Lookup errors completing after disposal also suppress onError.
    final closedDb = openTestDb();
    await closedDb.doWhenOpened((_) async {});
    await closedDb.close();
    final lookupErrors = <Object>[];
    final lookupTouch = CloudPlayTouch(
      traitsOf: testTraitsOf,
      db: closedDb,
      touchAccount: (_) async {},
      refreshSubsonic: (_) async {},
      isAccountReady: (_) => true,
      onError: (e, _) => lookupErrors.add(e),
    );
    lookupTouch.onOpenedPlaying(const (
      entryId: 1,
      trackId: TrackId(1),
      loadId: 1,
    ));
    lookupTouch.refreshSubsonicSong(const TrackId(2));
    lookupTouch.dispose();
    await pumpEventQueue();
    expect(lookupErrors, isEmpty);
  });

  test('hanging or real 500 Subsonic getSong during playback does not delay bytes, emit notices or log secrets', () async {
    final audio = mp3Stream(2048);
    final getSong1Started = Completer<void>();
    final getSong2Failed = Completer<void>();
    final releaseHang = Completer<void>();
    var failSecond = false;

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      if (!releaseHang.isCompleted) releaseHang.complete();
      await server.close(force: true);
    });
    server.listen((req) async {
      final path = req.uri.path;
      if (path.endsWith('/getOpenSubsonicExtensions.view')) {
        req.response.statusCode = 200;
        req.response.headers.contentType = ContentType.json;
        req.response.write(
          jsonEncode({
            'subsonic-response': {
              'status': 'ok',
              'version': '1.16.1',
              'openSubsonic': true,
              'openSubsonicExtensions': [
                {
                  'name': 'formPost',
                  'versions': [1],
                },
              ],
            },
          }),
        );
        await req.response.close();
        return;
      }
      if (path.endsWith('/getSong.view') || path.endsWith('/getSong')) {
        if (failSecond) {
          req.response.statusCode = 500;
          await req.response.close();
          if (!getSong2Failed.isCompleted) getSong2Failed.complete();
          return;
        }
        if (!getSong1Started.isCompleted) getSong1Started.complete();
        // Hold open until test explicitly releases after verifying playback first chunk.
        await releaseHang.future;
        req.response.statusCode = 200;
        req.response.headers.contentType = ContentType.json;
        req.response.write(
          jsonEncode({
            'subsonic-response': {
              'status': 'ok',
              'version': '1.16.1',
              'song': {'id': 's-1', 'title': 'Updated'},
            },
          }),
        );
        await req.response.close();
        return;
      }
      if (path.endsWith('/stream.view') || path.endsWith('/stream')) {
        req.response.statusCode = 206;
        req.response.headers.contentType = ContentType('audio', 'mpeg');
        req.response.headers.set(
          'content-range',
          'bytes 0-${audio.length - 1}/${audio.length}',
        );
        req.response.headers.contentLength = audio.length;
        req.response.add(audio);
        await req.response.close();
        return;
      }
      req.response.statusCode = 404;
      await req.response.close();
    });

    final tempDir = await Directory.systemTemp.createTemp('cloud-touch-');
    addTearDown(() => tempDir.delete(recursive: true));

    final hostUrl = 'http://127.0.0.1:${server.port}';
    final auth = SubsonicAuth.ldap('top-secret-password').toJson();
    final limiter = HostLimiter();
    addTearDown(limiter.dispose);
    final http = SourceHttpClient(limiter: limiter);
    addTearDown(http.close);

    late int sourceId;
    late TrackId track1;
    late TrackId track2;
    late CloudAccountSessions sessions;
    late CloudRemotePlayback playback;

    final h = await Harness.create(
      tracks: 0,
      prepare: (h) async {
        sourceId = await _insertSource(
          h.db,
          uid: 'src:sub-hang',
          kind: SourceKind.subsonic,
          name: 'My Navidrome',
          root: hostUrl,
          account: 'secret-user',
          configJson: cloudConfig('{}', auth),
        );
        track1 = TrackId(
          await _insertTrack(
            h.db,
            sourceId: sourceId,
            uid: 'trk:hang-1',
            locator: 's-1',
            title: 'Track One',
            sizeBytes: audio.length,
          ),
        );
        track2 = TrackId(
          await _insertTrack(
            h.db,
            sourceId: sourceId,
            uid: 'trk:hang-2',
            locator: 's-2',
            title: 'Track Two',
            sizeBytes: audio.length,
          ),
        );
        sessions = CloudAccountSessions(
          h.db,
          testCloudConnections(
            (kind, request) => SubsonicProvider(
              SubsonicClient.restore(
                http,
                (SourceAddress.parse(request.root!) as Ok).value
                    as SourceAddress,
                request.user!,
                {'auth': request.storedAuth},
              ),
            ),
            http: http,
          ),
          isNeedsLogin: (_) => false,
          onAuthFailed: (_) {},
        );
        await sessions.ready;
        playback = CloudRemotePlayback(db: h.db, sessions: sessions);
      },
      remote: _DeferredRemote(
        () => RoutedRemotePlayback(
          plugin: const NoRemotePlayback(),
          cloud: playback,
        ),
      ),
    );
    addTearDown(() async {
      await playback.close();
      await sessions.close();
      await h.close();
    });

    final refresher = SubsonicSongRefresh(
      h.db,
      traitsOf: testTraitsOf,
      providerFor: (uid) => sessions
          .providerFor(uid)
          .fold<StorageProvider?>((p) => p, (_) => null),
      reportAuthFailed: (_) async {},
      covers: SubsonicCoverImport(h.db, tempDir.path),
    );
    final prevLevel = Logger.root.level;
    Logger.root.level = Level.ALL;
    final records = <LogRecord>[];
    final logSub = Logger.root.onRecord.listen(records.add);
    addTearDown(() async {
      Logger.root.level = prevLevel;
      await logSub.cancel();
    });

    final touch = CloudPlayTouch(
      traitsOf: testTraitsOf,
      db: h.db,
      touchAccount: (_) async {},
      refreshSubsonic: (id) => refresher.refresh(id),
      isAccountReady: (_) => true,
    );
    addTearDown(touch.dispose);
    final playSub = h.c.openedPlaying.listen(touch.onOpenedPlaying);
    addTearDown(playSub.cancel);

    // 1. Start track1 through PlayerController: stream opens FIRST, then EngineLoaded triggers getSong.
    await h.c.playTracks([track1], context: ctx);
    await h.settle();
    final load1 = h.engine.loads.single;
    final uri1 = Uri.parse(load1.path);
    expect(uri1.host, '127.0.0.1');
    expect(getSong1Started.isCompleted, isFalse);

    final abandon1 = Completer<void>();
    addTearDown(() {
      if (!abandon1.isCompleted) abandon1.complete();
    });
    final options1 = await playback.openOptionsFor(
      uri1,
      abandoned: abandon1.future,
    );
    expect(options1?.format, 'mp3');

    // EngineLoaded fires -> triggers hanging getSong on server.
    h.engine.emit(EngineLoaded(load1.token, const Duration(minutes: 3)));
    await h.settle();
    await getSong1Started.future.timeout(const Duration(seconds: 2));

    // Playback bytes still stream in under 1 s while getSong hangs.
    final watch = Stopwatch()..start();
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final req1 = await client.getUrl(uri1);
    final res1 = await req1.close();
    final firstChunk = await res1.first;
    watch.stop();
    expect(firstChunk, isNotEmpty);
    expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
    if (!releaseHang.isCompleted) releaseHang.complete();
    abandon1.complete();

    // 2. Real HTTP 500 failure on getSong during track2 playback:
    //    swallowed with fine-level log, ZERO player notices, bytes keep streaming.
    failSecond = true;
    await h.c.playTracks([track2], context: ctx);
    await h.settle();
    final load2 = h.engine.loads.last;
    final uri2 = Uri.parse(load2.path);
    final abandon2 = Completer<void>();
    addTearDown(() {
      if (!abandon2.isCompleted) abandon2.complete();
    });
    final options2 = await playback.openOptionsFor(
      uri2,
      abandoned: abandon2.future,
    );
    expect(options2?.format, 'mp3');

    h.engine.emit(EngineLoaded(load2.token, const Duration(minutes: 3)));
    await h.settle();
    await getSong2Failed.future.timeout(const Duration(seconds: 2));
    await until(
      () => records.any(
        (r) => r.level == Level.FINE && r.message.contains('getSong'),
      ),
      timeout: const Duration(seconds: 2),
      what: 'fine-level getSong failure logged',
    );

    // Bytes continue streaming cleanly and zero playback notices were emitted.
    final req2 = await client.getUrl(uri2);
    final res2 = await req2.close();
    final body2 = await res2.expand((b) => b).toList();
    expect(body2, audio);
    expect(h.notices, isEmpty);
    abandon2.complete();

    final token = uri1.pathSegments.first;
    expect(
      records.any((r) => r.level == Level.FINE),
      isTrue,
      reason: 'fine-level records must be captured',
    );
    for (final r in records) {
      final line = '${r.message} ${r.error ?? ''}';
      expect(line, isNot(contains(hostUrl)));
      expect(line, isNot(contains('top-secret-password')));
      expect(line, isNot(contains('secret-user')));
      expect(line, isNot(contains(token)));
      expect(line, isNot(contains('http://')));
      expect(line, isNot(contains('https://')));
    }
  });

  test('replaying a Subsonic Library track after the refresh throttle refetches getSong and updates edited title', () async {
    var serverTitle = 'Moon';
    var getSongCalls = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) async {
      if (req.uri.path.endsWith('/rest/getSong.view')) {
        getSongCalls++;
        req.response
          ..statusCode = 200
          ..headers.set('content-type', 'application/json')
          ..write(
            jsonEncode({
              'subsonic-response': {
                'status': 'ok',
                'version': '1.16.1',
                'song': {
                  'id': 'moon-1',
                  'title': serverTitle,
                  'artist': 'Fixture',
                  'album': 'Moon',
                  'duration': 378,
                },
              },
            }),
          );
        await req.response.close();
        return;
      }
      req.response.statusCode = 404;
      await req.response.close();
    });

    final db = openTestDb();
    addTearDown(db.close);
    final hostUrl = 'http://127.0.0.1:${server.port}';
    final subSource = await _insertSource(
      db,
      uid: 'src:sub-replay',
      kind: SourceKind.subsonic,
      name: 'Navidrome',
      root: hostUrl,
      account: 'alice',
    );
    final trackId = await _insertTrack(
      db,
      sourceId: subSource,
      uid: 'trk:moon-1',
      locator: 'moon-1',
      title: 'Moon',
    );
    await (db.update(db.tracks)..where((t) => t.id.equals(trackId))).write(
      const TracksCompanion(inLibrary: Value(1)),
    );

    final http = SourceHttpClient(limiter: HostLimiter());
    addTearDown(http.close);
    final address =
        (SourceAddress.parse(hostUrl) as Ok<SourceAddress, Object>).value;
    final subClient = SubsonicClient.login(http, address, 'alice', 'pass');
    final subProvider = SubsonicProvider(subClient);
    final refresher = SubsonicSongRefresh(
      db,
      traitsOf: testTraitsOf,
      providerFor: (uid) => uid == 'src:sub-replay' ? subProvider : null,
      reportAuthFailed: (_) async {},
      covers: SubsonicCoverImport(db, Directory.systemTemp.path),
    );

    var clock = DateTime.utc(2026, 12, 19, 20, 0, 0);
    final touch = CloudPlayTouch(
      traitsOf: testTraitsOf,
      db: db,
      touchAccount: (_) async {},
      refreshSubsonic: (id) => refresher.refresh(id),
      isAccountReady: (_) => true,
      now: () => clock,
    );
    addTearDown(touch.dispose);

    // First play fetches getSong once.
    touch.onOpenedPlaying((entryId: 1, trackId: TrackId(trackId), loadId: 1));
    await until(() => getSongCalls == 1, what: 'initial getSong');

    // Server edits title; rapid replay within 30 s is throttled.
    serverTitle = 'Moon (edited)';
    clock = clock.add(const Duration(seconds: 15));
    touch.onOpenedPlaying((entryId: 2, trackId: TrackId(trackId), loadId: 2));
    await pumpEventQueue();
    expect(getSongCalls, 1);

    // Replaying after the 30 s throttle refetches getSong and updates the row.
    clock = clock.add(const Duration(seconds: 20));
    touch.onOpenedPlaying((entryId: 3, trackId: TrackId(trackId), loadId: 3));
    await until(() => getSongCalls == 2, what: 'second getSong after throttle');
    await until(
      () async =>
          (await (db.select(
            db.tracks,
          )..where((t) => t.id.equals(trackId))).getSingle()).title ==
          'Moon (edited)',
      what: 'edited title persisted',
    );
    expect(getSongCalls, 2);
  });

  test('cloudPlayTouchBootstrapProvider attaches to openedPlayingProvider once player is created', () async {
    late TrackId subTrack;
    final h = await Harness.create(
      tracks: 0,
      remote: _StaticCloudPort(),
      prepare: (h) async {
        final subId = await _insertSource(
          h.db,
          uid: 'src:sub-boot',
          kind: SourceKind.subsonic,
          name: 'Navidrome',
          root: 'https://nav.example/',
          account: 'alice',
        );
        subTrack = TrackId(
          await _insertTrack(
            h.db,
            sourceId: subId,
            uid: 'trk:sub-boot-1',
            locator: 'song-boot-1',
            title: 'Boot Song',
          ),
        );
      },
    );
    addTearDown(h.close);

    final refreshed = <int>[];
    final touch = CloudPlayTouch(
      traitsOf: testTraitsOf,
      db: h.db,
      touchAccount: (_) async {},
      refreshSubsonic: (id) async => refreshed.add(id),
      isAccountReady: (_) => true,
    );
    addTearDown(touch.dispose);

    final container = ProviderContainer(
      overrides: [
        playerControllerProvider.overrideWithValue(h.c),
        cloudPlayTouchProvider.overrideWithValue(touch),
      ],
    );
    addTearDown(container.dispose);

    final sub = container.listen(cloudPlayTouchBootstrapProvider, (_, _) {});
    addTearDown(sub.close);
    expect(container.read(playerCreatedProvider), isFalse);

    await container.read(playerPhaseProvider.notifier).attach(h.c);
    expect(container.read(playerCreatedProvider), isTrue);

    await h.c.playTracks([subTrack], context: ctx);
    await h.settle();
    h.engine.emit(
      EngineLoaded(h.engine.loads.last.token, const Duration(minutes: 3)),
    );
    await h.settle();
    await until(() => refreshed.length == 1, what: 'bootstrap refresh');
    expect(refreshed, [subTrack.value]);
  });

  test('metadata 401 on getSong keeps active playback URL serving 200 while real stream 401 marks needsLogin', () async {
    final audio = mp3Stream(2048);
    final getSong401 = Completer<void>();
    var failStreamAuth = false;

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) async {
      final path = req.uri.path;
      if (path.endsWith('/getOpenSubsonicExtensions.view')) {
        req.response.statusCode = 200;
        req.response.headers.contentType = ContentType.json;
        req.response.write(
          jsonEncode({
            'subsonic-response': {
              'status': 'ok',
              'version': '1.16.1',
              'openSubsonic': true,
              'openSubsonicExtensions': [
                {
                  'name': 'formPost',
                  'versions': [1],
                },
              ],
            },
          }),
        );
        await req.response.close();
        return;
      }
      if (path.endsWith('/getSong.view') || path.endsWith('/getSong')) {
        req.response.statusCode = 401;
        await req.response.close();
        if (!getSong401.isCompleted) getSong401.complete();
        return;
      }
      if (path.endsWith('/stream.view') || path.endsWith('/stream')) {
        if (failStreamAuth) {
          req.response.statusCode = 401;
          await req.response.close();
          return;
        }
        req.response.statusCode = 206;
        req.response.headers.contentType = ContentType('audio', 'mpeg');
        req.response.headers.set(
          'content-range',
          'bytes 0-${audio.length - 1}/${audio.length}',
        );
        req.response.headers.contentLength = audio.length;
        req.response.add(audio);
        await req.response.close();
        return;
      }
      req.response.statusCode = 404;
      await req.response.close();
    });

    final db = openTestDb();
    addTearDown(db.close);
    final tempDir = await Directory.systemTemp.createTemp('cloud-touch-401-');
    addTearDown(() => tempDir.delete(recursive: true));

    final hostUrl = 'http://127.0.0.1:${server.port}';
    final auth = SubsonicAuth.ldap('secret-pass').toJson();
    final sourceId = await _insertSource(
      db,
      uid: 'src:sub-meta-401',
      kind: SourceKind.subsonic,
      name: 'Navidrome',
      root: hostUrl,
      account: 'alice',
      configJson: cloudConfig('{}', auth),
    );
    final track1 = TrackId(
      await _insertTrack(
        db,
        sourceId: sourceId,
        uid: 'trk:meta-401-1',
        locator: 's-1',
        title: 'Track One',
        sizeBytes: audio.length,
      ),
    );
    final track2 = TrackId(
      await _insertTrack(
        db,
        sourceId: sourceId,
        uid: 'trk:meta-401-2',
        locator: 's-2',
        title: 'Track Two',
        sizeBytes: audio.length,
      ),
    );

    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appPathsProvider.overrideWithValue(TestAppPaths.single(tempDir)),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        extensionRegistryProvider.overrideWithValue(
          ExtensionRegistry()..install(const [OnlineExtension()]),
        ),
        cloudServicesOverride(
          decode: (_, _) => throw UnsupportedError('unused'),
          saveCover: (_) async => '',
        ),
      ],
    );
    addTearDown(container.dispose);

    final sessions = container.read(cloudAccountSessionsProvider);
    final sync = container.read(cloudSyncProvider);
    final playback = container.read(cloudPlaybackProvider);
    final touch = container.read(cloudPlayTouchProvider);
    await sessions.ready;

    // 1. Open track1 stream through the production loopback proxy.
    final stream1 = await playback.urlFor(
      RemoteTrackRef(
        sourceId: sourceId,
        origin: const CloudOrigin(
          'src:sub-meta-401',
          kind: SourceKind.subsonic,
        ),
        account: 'alice',
        locator: 's-1',
        trackId: track1.value,
        durationMs: 180000,
      ),
    ) as RemoteStream;
    final abandon1 = Completer<void>();
    addTearDown(() {
      if (!abandon1.isCompleted) abandon1.complete();
    });
    final options1 = await playback.openOptionsFor(
      stream1.uri,
      abandoned: abandon1.future,
    );
    expect(options1?.format, 'mp3');

    // 2. Trigger production CloudPlayTouch; getSong replies 401.
    touch.onOpenedPlaying((entryId: 1, trackId: track1, loadId: 1));
    await getSong401.future.timeout(const Duration(seconds: 2));
    await pumpEventQueue();

    // Active playback URL must keep serving 200 and session must stay live.
    expect(sync.status('src:sub-meta-401').phase, isNot(SyncPhase.needsLogin));
    expect(
      sessions.providerFor('src:sub-meta-401'),
      isA<Ok<StorageProvider, CloudProviderFailure>>(),
    );

    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    final req1 = await client.getUrl(stream1.uri);
    final res1 = await req1.close();
    final body1 = await res1.expand((b) => b).toList();
    expect(res1.statusCode, 200);
    expect(body1, audio);
    abandon1.complete();

    // 3. Real stream 401 still marks the account needsLogin.
    failStreamAuth = true;
    final stream2 = await playback.urlFor(
      RemoteTrackRef(
        sourceId: sourceId,
        origin: const CloudOrigin(
          'src:sub-meta-401',
          kind: SourceKind.subsonic,
        ),
        account: 'alice',
        locator: 's-2',
        trackId: track2.value,
        durationMs: 180000,
      ),
    ) as RemoteStream;
    final abandon2 = Completer<void>();
    addTearDown(() {
      if (!abandon2.isCompleted) abandon2.complete();
    });
    expect(
      await playback.openOptionsFor(stream2.uri, abandoned: abandon2.future),
      isNull,
    );
    expect(sync.status('src:sub-meta-401').phase, SyncPhase.needsLogin);
    abandon2.complete();
  });

  test('a song of a kind without a source is only touched', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final sourceId = await _insertSource(
      db,
      uid: 'src:gone',
      kind: 'gone-cloud',
      name: 'Gone',
      root: '',
    );
    final trackId = await _insertTrack(
      db,
      sourceId: sourceId,
      uid: 'trk:gone',
      locator: 'a.mp3',
      title: 'A',
    );
    await upsertTrackDetails(
      db,
      TrackDetailsCompanion(
        trackId: Value(trackId),
        coverSrc: Value(jsonEncode(['cover.jpg', 'r'])),
      ),
    );

    final calls = <String>[];
    final touch = CloudPlayTouch(
      db: db,
      traitsOf: testTraitsOf,
      touchAccount: (_) async => calls.add('touch'),
      refreshSubsonic: (_) async => calls.add('refresh'),
      importWebDavCover: (_, _, _, _) async => calls.add('cover'),
      isAccountReady: (_) => true,
    );
    addTearDown(touch.dispose);

    touch.onOpenedPlaying((entryId: 1, trackId: TrackId(trackId), loadId: 1));
    await until(() => calls.isNotEmpty, what: 'touch');
    await pumpEventQueue(times: 100);
    expect(calls, ['touch']);
  });

  test('WebDAV playback open imports missing cover on demand using stored cover_src', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final davId = await _insertSource(
      db,
      uid: 'src:dav-cov',
      kind: SourceKind.webdav,
      name: 'NAS',
      root: 'https://dav.example/',
    );
    final missingCoverId = await _insertTrack(
      db,
      sourceId: davId,
      uid: 'trk:dav-cov-1',
      locator: 'Album/track17.flac',
      title: 'Track 17',
    );
    final hasCoverId = await _insertTrack(
      db,
      sourceId: davId,
      uid: 'trk:dav-cov-2',
      locator: 'Album/track18.flac',
      title: 'Track 18',
    );
    await (db.update(db.tracks)..where((t) => t.id.equals(hasCoverId))).write(
      const TracksCompanion(coverKey: Value('already-present')),
    );
    await upsertTrackDetails(
      db,
      TrackDetailsCompanion(
        trackId: Value(missingCoverId),
        coverSrc: Value(jsonEncode(['Album/track17.jpg', 'rev-17'])),
      ),
    );
    await upsertTrackDetails(
      db,
      TrackDetailsCompanion(
        trackId: Value(hasCoverId),
        coverSrc: Value(jsonEncode(['Album/track18.jpg', 'rev-18'])),
      ),
    );

    final imported = <(int, String, String, String)>[];
    final touch = CloudPlayTouch(
      traitsOf: testTraitsOf,
      db: db,
      touchAccount: (_) async {},
      refreshSubsonic: (_) async {},
      importWebDavCover: (sourceId, uid, coverLocator, coverSrc) async {
        imported.add((sourceId, uid, coverLocator, coverSrc));
      },
      isAccountReady: (_) => true,
    );
    addTearDown(touch.dispose);

    touch.onOpenedPlaying((
      entryId: 1,
      trackId: TrackId(missingCoverId),
      loadId: 1,
    ));
    await until(() => imported.length == 1, what: 'WebDAV cover on play');
    expect(imported.single, (
      davId,
      'src:dav-cov',
      'Album/track17.jpg',
      jsonEncode(['Album/track17.jpg', 'rev-17']),
    ));

    // A WebDAV track that already has cover_key triggers no cover download.
    touch.onOpenedPlaying((
      entryId: 2,
      trackId: TrackId(hasCoverId),
      loadId: 2,
    ));
    await pumpEventQueue();
    expect(imported, hasLength(1));
  });
}

class _StaticCloudPort extends NoRemotePlayback {
  @override
  Future<Playable> urlFor(RemoteTrackRef ref) async => RemoteStream(
    Uri.parse(
      'http://127.0.0.1:4321/tok/source-cloud/'
      '${(ref.origin as CloudOrigin).sourceUid}/${ref.trackId ?? 1}',
    ),
    ref.durationMs,
    origin: ref.origin,
    sourceName: 'Navidrome',
  );
}

class _DeferredRemote implements RemotePlayback {
  _DeferredRemote(this._target);
  final RemotePlayback Function() _target;

  @override
  Future<Playable> urlFor(RemoteTrackRef ref) => _target().urlFor(ref);

  @override
  Future<RemoteOpenOptions?> openOptionsFor(
    Uri uri, {
    required Future<void> abandoned,
  }) => _target().openOptionsFor(uri, abandoned: abandoned);

  @override
  Future<RemoteFailure?> failureOf(Uri uri) => _target().failureOf(uri);

  @override
  RemoteFailure? startLost(Uri uri) => _target().startLost(uri);

  @override
  void prepare(Uri uri) => _target().prepare(uri);
}
