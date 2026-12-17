import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/cloud/cloud_credentials.dart';
import 'package:hilody/src/library/data/cloud/playback/cloud_account_sessions.dart';
import 'package:hilody/src/library/data/cloud/playback/cloud_remote_playback.dart';
import 'package:hilody/src/library/data/cloud/subsonic/subsonic_cover_import.dart';
import 'package:hilody/src/library/data/cloud/subsonic/subsonic_song_refresh.dart';
import 'package:hilody/src/library/state/cloud/cloud_play_touch.dart';
import 'package:hilody/src/library/state/info/song_details_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/remote_origin.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/storage/data/net/host_limiter.dart';
import 'package:hilody/src/storage/data/net/source_http_client.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_auth.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_client.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_provider.dart';
import 'package:hilody/src/storage/domain/cloud/source_error.dart';
import 'package:logging/logging.dart';

import '../../../database/support/test_db.dart';
import '../../../online/proxy/support/sniff_bytes.dart';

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

Future<void> _pumpMicrotasks() =>
    Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  test('touch is updated per cloud play and throttled to once per minute per account', () async {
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
      db: db,
      touchAccount: (uid) async => touched.add(uid),
      refreshSubsonic: (id) async => refreshed.add(id),
      isAccountReady: (_) => true,
      now: () => clock,
    );

    // Paused restore does not touch or refresh.
    touch.onNowPlaying(
      NowPlaying(entryId: 1, trackId: TrackId(subTrack1), playing: false),
    );
    await _pumpMicrotasks();
    expect(touched, isEmpty);
    expect(refreshed, isEmpty);

    // Starting playback touches and schedules Subsonic refresh.
    touch.onNowPlaying(
      NowPlaying(entryId: 1, trackId: TrackId(subTrack1), playing: true),
    );
    await _pumpMicrotasks();
    expect(touched, ['src:sub-1']);
    expect(refreshed, [subTrack1]);

    // Different track on same account within 1 minute skips touch, refreshes new track.
    clock = clock.add(const Duration(seconds: 30));
    touch.onNowPlaying(
      NowPlaying(entryId: 2, trackId: TrackId(subTrack2), playing: true),
    );
    await _pumpMicrotasks();
    expect(touched, ['src:sub-1']);
    expect(refreshed, [subTrack1, subTrack2]);

    // WebDAV account touches independently and never triggers Subsonic refresh.
    touch.onNowPlaying(
      NowPlaying(entryId: 3, trackId: TrackId(davTrack), playing: true),
    );
    await _pumpMicrotasks();
    expect(touched, ['src:sub-1', 'src:dav-1']);
    expect(refreshed, [subTrack1, subTrack2]);

    // Local track neither touches nor refreshes.
    touch.onNowPlaying(
      NowPlaying(entryId: 4, trackId: TrackId(localTrack), playing: true),
    );
    await _pumpMicrotasks();
    expect(touched, ['src:sub-1', 'src:dav-1']);
    expect(refreshed, [subTrack1, subTrack2]);

    // After 1 minute, replaying subTrack1 touches again but does NOT re-refresh in same session.
    clock = clock.add(const Duration(seconds: 31));
    touch.onNowPlaying(
      NowPlaying(entryId: 5, trackId: TrackId(subTrack1), playing: true),
    );
    await _pumpMicrotasks();
    expect(touched, ['src:sub-1', 'src:dav-1', 'src:sub-1']);
    expect(refreshed, [subTrack1, subTrack2]);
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
      db: db,
      touchAccount: (_) async {},
      refreshSubsonic: (id) async => refreshed.add(id),
      isAccountReady: (_) => ready,
    );

    touch.onNowPlaying(
      NowPlaying(entryId: 1, trackId: TrackId(trackId), playing: true),
    );
    await _pumpMicrotasks();
    expect(refreshed, isEmpty);

    // Once signed back in, opening Song Info or playing refreshes once.
    ready = true;
    touch.refreshSubsonicSong(TrackId(trackId));
    await _pumpMicrotasks();
    expect(refreshed, [trackId]);

    // Second call in same session is throttled.
    touch.refreshSubsonicSong(TrackId(trackId));
    await _pumpMicrotasks();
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
      db: db,
      touchAccount: (_) async {},
      refreshSubsonic: (id) async => refreshed.add(id),
      isAccountReady: (_) => true,
    );
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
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
    await _pumpMicrotasks();
    expect(refreshed, isEmpty);

    // Opening Song Info on Subsonic refreshes once.
    final subSub = container.listen(
      songDetailsProvider(TrackId(subTrack)),
      (_, _) {},
    );
    addTearDown(subSub.close);
    await container.read(songDetailsProvider(TrackId(subTrack)).future);
    await _pumpMicrotasks();
    expect(refreshed, [subTrack]);

    // Later playing the same track shares the session throttle (no second refresh).
    touch.onNowPlaying(
      NowPlaying(entryId: 1, trackId: TrackId(subTrack), playing: true),
    );
    await _pumpMicrotasks();
    expect(refreshed, [subTrack]);
  });

  test('hanging or failing Subsonic getSong does not delay playback first chunk or log secrets', () async {
    final audio = mp3Stream(2048);
    final getSongStarted = Completer<void>();
    final releaseHang = Completer<void>();
    var failSecond = false;

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      if (!releaseHang.isCompleted) releaseHang.complete();
      await server.close(force: true);
    });
    server.listen((req) async {
      final path = req.uri.path;
      if (path.endsWith('/getSong.view') || path.endsWith('/getSong')) {
        if (!getSongStarted.isCompleted) getSongStarted.complete();
        if (failSecond) {
          req.response.statusCode = 500;
          await req.response.close();
          return;
        }
        // Hang 10 s (or until test teardown releases it).
        await Future.any([
          releaseHang.future,
          Future<void>.delayed(const Duration(seconds: 10)),
        ]);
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

    final db = openTestDb();
    addTearDown(db.close);
    final tempDir = await Directory.systemTemp.createTemp('cloud-touch-');
    addTearDown(() => tempDir.delete(recursive: true));

    final hostUrl = 'http://127.0.0.1:${server.port}';
    final auth = SubsonicAuth.ldap('top-secret-password').toJson();
    final sourceId = await _insertSource(
      db,
      uid: 'src:sub-hang',
      kind: SourceKind.subsonic,
      name: 'My Navidrome',
      root: hostUrl,
      account: 'secret-user',
      configJson: cloudConfig('{}', auth),
    );
    final track1 = await _insertTrack(
      db,
      sourceId: sourceId,
      uid: 'trk:hang-1',
      locator: 's-1',
      title: 'Track One',
      sizeBytes: audio.length,
    );
    final track2 = await _insertTrack(
      db,
      sourceId: sourceId,
      uid: 'trk:hang-2',
      locator: 's-2',
      title: 'Track Two',
      sizeBytes: audio.length,
    );

    final limiter = HostLimiter();
    addTearDown(limiter.dispose);
    final http = SourceHttpClient(limiter: limiter);
    addTearDown(http.close);

    final sessions = CloudAccountSessions(
      db,
      (kind, address, user, {password, storedAuth}) => SubsonicProvider(
        SubsonicClient.restore(http, address, user, {'auth': storedAuth}),
      ),
      isNeedsLogin: (_) => false,
      onAuthFailed: (_) {},
    );
    addTearDown(sessions.close);
    await sessions.ready;

    final playback = CloudRemotePlayback(db: db, sessions: sessions);
    addTearDown(playback.close);

    final refresher = SubsonicSongRefresh(
      db,
      clientFor: sessions.subsonicClientFor,
      reportAuthFailed: (_) async {},
      covers: SubsonicCoverImport(db, tempDir.path),
    );
    final records = <LogRecord>[];
    final logSub = Logger.root.onRecord.listen(records.add);
    addTearDown(logSub.cancel);

    final touch = CloudPlayTouch(
      db: db,
      touchAccount: (_) async {},
      refreshSubsonic: (id) => refresher.refresh(id),
      isAccountReady: (_) => true,
    );

    // Trigger refresh with hanging getSong (10 s) and simultaneously open playback stream.
    touch.onNowPlaying(
      NowPlaying(entryId: 1, trackId: TrackId(track1), playing: true),
    );
    await getSongStarted.future.timeout(const Duration(seconds: 2));

    final watch = Stopwatch()..start();
    final playable = await playback.urlFor(
      RemoteTrackRef(
        sourceId: sourceId,
        origin: const CloudOrigin('src:sub-hang', kind: SourceKind.subsonic),
        account: 'secret-user',
        locator: 's-1',
        durationMs: null,
      ),
    );
    expect(playable, isA<RemoteStream>());
    final stream = playable as RemoteStream;
    expect(stream.uri.host, '127.0.0.1');

    final abandon = Completer<void>();
    addTearDown(() {
      if (!abandon.isCompleted) abandon.complete();
    });
    final options = await playback.openOptionsFor(
      stream.uri,
      abandoned: abandon.future,
    );
    expect(options?.format, 'mp3');

    final client = HttpClient();
    addTearDown(client.close);
    final req = await client.getUrl(stream.uri);
    final res = await req.close();
    final firstChunk = await res.first;
    watch.stop();
    expect(firstChunk, isNotEmpty);
    expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
    if (!releaseHang.isCompleted) releaseHang.complete();

    // Also test a throwing refresh (500): swallowed with no exception and no secret in logs.
    failSecond = true;
    final failingTouch = CloudPlayTouch(
      db: db,
      touchAccount: (_) async {},
      refreshSubsonic: (_) async =>
          throw const SourceError(SourceErrorKind.unreachable),
      isAccountReady: (_) => true,
    );
    failingTouch.onNowPlaying(
      NowPlaying(entryId: 2, trackId: TrackId(track2), playing: true),
    );
    await _pumpMicrotasks();

    for (final r in records) {
      final line = '${r.message} ${r.error ?? ''}';
      expect(line, isNot(contains(hostUrl)));
      expect(line, isNot(contains('top-secret-password')));
      expect(line, isNot(contains('secret-user')));
    }
  });
}
