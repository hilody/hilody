import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:drift/drift.dart'
    show ApplyInterceptor, QueryExecutor, QueryInterceptor, Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/data/playable_resolver.dart';
import 'package:hilody/src/playback/data/remote_open_coordinator.dart';
import 'package:hilody/src/playback/data/stream_cache/next_filler.dart';
import 'package:hilody/src/playback/data/stream_cache/stream_entry_file.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/library/data/cloud/cloud_credentials.dart';
import 'package:hilody/src/library/data/cloud/playback/cloud_account_sessions.dart';
import 'package:hilody/src/library/data/cloud/playback/cloud_proxy_paths.dart';
import 'package:hilody/src/library/data/cloud/playback/cloud_remote_playback.dart';
import 'package:hilody/src/library/state/cloud/cloud_play_touch.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/remote_origin.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:hilody/src/playback/data/stream_cache/stream_store.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/state/stream_store_provider.dart';
import 'package:hilody_source_api/hilody_source_api.dart';

import '../../../database/support/test_db.dart';
import '../../../online/proxy/support/sniff_bytes.dart';
import '../../../playback/stream_cache/store_harness.dart';
import '../../../playback/support/manual_open_clock.dart';
import '../../../support/async_settle.dart';
import '../../../support/memory_settings_store.dart';
import '../../../support/test_app_paths.dart';
import '../../../support/test_cloud_connections.dart';

typedef _Asked = ({
  String locator,
  int start,
  int? end,
  SourcePriority priority,
});

/// Files behind ranged requests.
class _Server implements StorageProvider {
  final files = <String, Uint8List>{};
  final asked = <_Asked>[];
  var headers = <String, String>{};

  /// More headers, asked anew for every answer.
  Map<String, String> Function()? stamp;
  SourceError? failure;

  /// Answered to requests below playback priority alone.
  SourceError? backgroundFailure;

  int get bytesAsked => asked.fold(0, (sum, r) {
    final length = files[r.locator]!.length;
    return sum + math.min<int>(r.end ?? length - 1, length - 1) - r.start + 1;
  });

  @override
  Future<Result<SourceStreamResponse, SourceError>> openRange(
    String locator, {
    required int start,
    int? endInclusive,
    SourcePriority priority = SourcePriority.playback,
    required CancelToken cancel,
  }) async {
    asked.add((
      locator: locator,
      start: start,
      end: endInclusive,
      priority: priority,
    ));
    final refused =
        failure ??
        (priority == SourcePriority.playback ? null : backgroundFailure);
    if (refused != null) return Err(refused);
    final data = files[locator]!;
    final end = math.min(endInclusive ?? data.length - 1, data.length - 1);
    return Ok(
      SourceStreamResponse(
        status: 206,
        headers: {
          ...headers,
          ...?stamp?.call(),
          'content-length': '${end - start + 1}',
          'content-range': 'bytes $start-$end/${data.length}',
        },
        body: Stream.value(Uint8List.sublistView(data, start, end + 1)),
        close: () {},
      ),
    );
  }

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

/// A WebDAV-like provider: it scans.
class _Dav extends _Server implements RemoteScanProvider {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('This fake does not scan');
}

/// A Subsonic-like provider: it refreshes songs.
class _Sub extends _Server implements SongRefreshProvider {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('This fake does not refresh songs');
}

/// A provider whose source may forbid keeping a song.
class _Keeping extends _Dav implements KeepPolicyProvider {
  var questions = 0;
  Future<Result<bool, SourceError>> Function() answer = () async =>
      const Ok(true);

  @override
  Future<Result<bool, SourceError>> mayKeep(
    String locator, {
    required CancelToken cancel,
  }) {
    questions++;
    return answer();
  }
}

class _Network implements NetworkCost {
  @override
  NetworkCostLevel current = NetworkCostLevel.unmetered;
  @override
  Stream<NetworkCostLevel> get changes => const Stream.empty();
  @override
  Future<void> dispose() async {}
}

/// Counts the queries over `tracks`; [stuck] stops every query from answering.
class _Reads extends QueryInterceptor {
  var tracks = 0;
  Completer<void>? stuck;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    if (statement.contains('FROM tracks')) tracks++;
    await stuck?.future;
    return super.runSelect(executor, statement, args);
  }
}

typedef _Account = ({int id, String uid});

/// A file that passes as FLAC; [seed] makes another one of the same size.
Uint8List _flac(int length, {int seed = 0}) => Uint8List.fromList([
  ...text('fLaC'),
  for (var i = 4; i < length; i++) (i * 7 + seed) % 251,
]);

Future<Uint8List> _get(Uri uri, String? range) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(uri);
    if (range != null) request.headers.set('range', range);
    final response = await request.close();
    final out = BytesBuilder(copy: false);
    await for (final chunk in response) {
      out.add(chunk);
    }
    return out.takeBytes();
  } finally {
    client.close(force: true);
  }
}

void main() {
  const size = 300 << 10;
  const limits = ProxyLimits(
    chunkBytes: 100 << 10,
    readBytes: 32 << 10,
    minChunkProgress: 1,
    reconnectDelay: Duration(milliseconds: 5),
    reconnectDelayCap: Duration(milliseconds: 10),
  );

  late Directory dir;
  late AppDatabase db;
  late _Reads reads;
  late _Network network;
  late Set<String> needsLogin;
  late List<String> authFailed;
  late List<String> reachable;
  late Map<String, StorageProvider> providers;
  late CloudAccountSessions sessions;
  late StreamStore store;
  late CloudRemotePlayback cloud;

  Future<StreamStore> openStore() async {
    final opened = StreamStore(
      Directory('${dir.path}/stream'),
      freeSpace: (_) async => null,
    );
    await opened.ready;
    return opened;
  }

  CloudRemotePlayback playback({
    OpenClock clock = const SystemOpenClock(),
    NextFiller? filler,
  }) => CloudRemotePlayback(
    filler: filler,
    clock: clock,
    db: db,
    sessions: sessions,
    store: store,
    onReachable: reachable.add,
    networkCost: network,
    limits: limits,
  );

  CloudAccountSessions watchAccounts() => CloudAccountSessions(
    db,
    testCloudConnections(
      (kind, request) => providers['$kind:${request.user}']!,
    ),
    isNeedsLogin: needsLogin.contains,
    onAuthFailed: (uid) {
      needsLogin.add(uid);
      authFailed.add(uid);
    },
  );

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('cloud-store');
    reads = _Reads();
    db = AppDatabase(
      NativeDatabase.memory(setup: configureConnection).interceptWith(reads),
    );
    network = _Network();
    needsLogin = {};
    authFailed = [];
    reachable = [];
    providers = {};
    sessions = watchAccounts();
    store = await openStore();
    cloud = playback();
  });

  tearDown(() async {
    await cloud.close();
    await sessions.close();
    await store.close();
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<_Account> addAccount(
    String kind, {
    String user = 'alice',
    String password = 'secret',
  }) async {
    final id = await addSource(
      db,
      kind: kind,
      name: 'NAS $user',
      root: 'https://nas.internal/music',
    );
    await (db.update(db.sources)..where((s) => s.id.equals(id))).write(
      SourcesCompanion(
        account: Value(user),
        configJson: Value(cloudConfig('{}', {'password': password})),
      ),
    );
    await db
        .into(db.sourceMounts)
        .insert(SourceMountsCompanion.insert(sourceId: Value(id), addedAt: 1));
    final row = await (db.select(
      db.sources,
    )..where((s) => s.id.equals(id))).getSingle();
    await until(() => sessions.live(row.uid) != null, what: 'account');
    return (id: id, uid: row.uid);
  }

  /// A WebDAV account with one song `a` of [length] bytes.
  Future<(_Dav, _Account, int)> davSong({
    int length = size,
    _Dav? server,
  }) async {
    final nas = server ?? _Dav();
    nas.files['a'] = _flac(length);
    providers['webdav:alice'] = nas;
    final account = await addAccount(SourceKind.webdav);
    final track = await addTrack(db, account.id, locator: 'a');
    return (nas, account, track);
  }

  StreamKey keyOf(_Account account, String locator) =>
      StreamKey(StreamRoute.cloud, account.uid, locator);

  bool whole(_Account account, {String locator = 'a', int length = size}) =>
      store.lookup(keyOf(account, locator))?.ranges.covers(length) ?? false;

  Future<Uri> urlOf(_Account account, int track) async {
    await sessions.ready;
    await cloud.listener.ready;
    return buildCloudProxyUrl(
      cloud.listener.port!,
      cloud.token.value,
      account.uid,
      track,
    );
  }

  /// One playback of the song: opens it, reads [ranges] and leaves. Null when
  /// it does not open. With [stores] it leaves only once a copy holds bytes.
  Future<List<Uint8List>?> play(
    _Account account,
    int track, {
    String locator = 'a',
    List<String?> ranges = const [null],
    bool stores = true,
    Future<void> Function()? opened,
  }) async {
    final uri = await urlOf(account, track);
    final leave = Completer<void>();
    final options = await cloud.openOptionsFor(uri, abandoned: leave.future);
    if (options == null) return null;
    final session = cloud.lookup(canonicalCloudProxyUrl(uri)!)!.cacheSession;
    await opened?.call();
    final bodies = [for (final range in ranges) await _get(uri, range)];
    if (stores) {
      await until(
        () => (store.lookup(keyOf(account, locator))?.ranges.length ?? 0) > 0,
        what: 'a stored copy',
      );
    }
    leave.complete();
    await until(() => cloud.openPlaythroughs == 0, what: 'the end');
    await session?.filled;
    await store.settle();
    return bodies;
  }

  test('a song heard whole plays again without the server', () async {
    final (nas, account, track) = await davSong();
    nas.files['b'] = _flac(size);
    final other = await addTrack(db, account.id, locator: 'b');
    expect(await play(account, track), [nas.files['a']]);
    expect(whole(account), isTrue);

    nas.asked.clear();
    reachable.clear();
    nas.failure = const SourceError(SourceErrorKind.unreachable);
    expect(await play(account, track), [nas.files['a']]);
    expect(nas.asked, isEmpty);
    // Stored bytes say nothing about the server.
    expect(reachable, isEmpty);
    expect(await play(account, other, locator: 'b', stores: false), isNull);
    expect(await cloud.failureOf(await urlOf(account, other)), isNotNull);
  });

  test('a row is told the song is stored only when an open would take the '
      'copy', () async {
    final (_, account, track) = await davSong();
    Future<bool> stored() async {
      await sessions.ready;
      final got = await LocalPlayableResolver(
        db,
        remote: cloud,
      ).resolve([TrackId(track)]);
      final playable = got[TrackId(track)];
      return playable is RemoteStream && playable.cached;
    }

    Future<void> set({int? sizeBytes, String? scanError}) =>
        (db.update(db.tracks)..where((t) => t.id.equals(track))).write(
          TracksCompanion(
            sizeBytes: Value(sizeBytes),
            scanError: Value(scanError),
          ),
        );

    expect(await stored(), isFalse, reason: 'nothing stored yet');
    await play(account, track);
    expect(await stored(), isTrue);
    await set(sizeBytes: size + 1);
    expect(await stored(), isFalse);
    await set(scanError: 'cloud_gone');
    expect(await stored(), isFalse);
    await set();
    expect(await stored(), isTrue);
  });

  RemoteTrackRef refOf(_Account account, int track, [String locator = 'a']) =>
      RemoteTrackRef(
        sourceId: account.id,
        origin: CloudOrigin(account.uid, kind: SourceKind.webdav),
        account: 'alice',
        locator: locator,
        durationMs: null,
        trackId: track,
      );

  /// A copy of [locator] already in the store, without playing it.
  Future<void> keep(_Account account, String locator) async {
    final copy = (await store.create(
      keyOf(account, locator),
      StreamEntryInfo(trackUid: locator, total: 100, format: 'flac'),
    ))!;
    store.write(copy, 0, Uint8List(100));
    await store.closeCopy(copy);
  }

  test('stored songs add no query to the one that resolves them', () async {
    final account = await addAccount(SourceKind.webdav);
    providers['webdav:alice'] = _Dav();
    final ids = <TrackId>[];
    for (var i = 0; i < 50; i++) {
      ids.add(TrackId(await addTrack(db, account.id, locator: '$i')));
      await keep(account, '$i');
    }
    await sessions.ready;
    reads.tracks = 0;

    final got = await LocalPlayableResolver(db, remote: cloud).resolve(ids);

    expect(
      got.values.where((p) => p is RemoteStream && p.cached),
      hasLength(50),
    );
    expect(reads.tracks, 1);
  });

  test('a database that stops answering does not hold the stream', () async {
    final (_, account, track) = await davSong();
    await keep(account, 'a');
    await sessions.ready;
    await cloud.listener.ready;
    reads.stuck = Completer<void>();
    addTearDown(() => reads.stuck?.complete());

    Playable? got;
    unawaited(cloud.urlFor(refOf(account, track)).then((p) => got = p));
    await until(() => got != null, what: 'the stream');

    expect((got! as RemoteStream).cached, isTrue);
  });

  for (final online in [true, false]) {
    for (final inTime in [true, false]) {
      test('a store still being scanned leaves the song playable, '
          '${online ? 'with' : 'without'} the server, scan '
          '${inTime ? 'done' : 'not done'} in time', () async {
        final (nas, account, track) = await davSong();
        await play(account, track);
        await cloud.close();
        await store.close();
        final pauses = Pauses();
        final scan = pauses.hold('scan');
        store = StreamStore(
          Directory('${dir.path}/stream'),
          freeSpace: (_) async => null,
          pause: pauses.call,
        );
        addTearDown(pauses.releaseAll);
        final clock = ManualOpenClock();
        cloud = playback(clock: clock);
        await sessions.ready;
        await cloud.listener.ready;
        if (!online) {
          nas.failure = const SourceError(SourceErrorKind.unreachable);
        }

        Playable? got;
        unawaited(cloud.urlFor(refOf(account, track)).then((p) => got = p));
        await scan.reached;
        await pumpEventQueue();
        expect(got, isNull);
        inTime ? scan.release() : clock.advance(limits.readyWait);
        await until(() => got != null, what: 'the stream');

        expect((got! as RemoteStream).cached, inTime);
      });
    }
  }

  test('a song heard halfway downloads the rest and one check', () async {
    const length = 2560 << 10;
    const half = length ~/ 2;
    final (nas, account, track) = await davSong(length: length);
    await play(account, track, ranges: ['bytes=0-${half - 1}']);
    nas.asked.clear();

    expect(await play(account, track), [nas.files['a']]);
    expect(
      nas.bytesAsked,
      lessThanOrEqualTo(length - half + (64 << 10) + limits.chunkBytes),
    );
    expect(whole(account, length: length), isTrue);
  });

  for (final (name, format) in [
    (
      'MP3 with an ID3v1 tag',
      concat([mp3Stream(size - 128), text('TAG'), zeros(125)]),
    ),
    ('FLAC', _flac(size)),
    ('M4A', concat([ftyp(32), zeros(size - 32)])),
    ('OGG', concat([text('OggS'), zeros(size - 4)])),
    ('WAV', concat([text('RIFF'), zeros(4), text('WAVE'), zeros(size - 12)])),
  ]) {
    test('$name read at its end first becomes a whole copy', () async {
      final (nas, account, track) = await davSong();
      nas.files['a'] = format;
      final bodies = await play(
        account,
        track,
        ranges: ['bytes=${size - 4096}-', null],
      );
      expect(bodies, [Uint8List.sublistView(format, size - 4096), format]);
      expect(whole(account), isTrue);

      nas.asked.clear();
      expect(await play(account, track), [format]);
      expect(nas.asked, isEmpty);
    });
  }

  group('a changed database row', () {
    Future<void> setRow(int track, {int? sizeBytes, String? revision}) =>
        (db.update(db.tracks)..where((t) => t.id.equals(track))).write(
          TracksCompanion(
            sizeBytes: Value(sizeBytes),
            revision: Value(revision),
          ),
        );

    /// Whether a playback downloaded anything.
    Future<bool> downloads(_Server nas, _Account account, int track) async {
      nas.asked.clear();
      expect(await play(account, track), [nas.files['a']]);
      return nas.asked.isNotEmpty;
    }

    Future<(_Server, _Account, int)> subSong() async {
      final nas = _Sub()..files['a'] = _flac(size);
      providers['subsonic:alice'] = nas;
      final account = await addAccount(SourceKind.subsonic);
      final track = await addTrack(
        db,
        account.id,
        locator: 'a',
        status: TrackStatus.remote,
      );
      return (nas, account, track);
    }

    for (final kind in [SourceKind.webdav, SourceKind.subsonic]) {
      test('$kind: another size drops the copy', () async {
        final (nas, account, track) = kind == SourceKind.webdav
            ? await davSong()
            : await subSong();
        await setRow(track, sizeBytes: size);
        expect(await downloads(nas, account, track), isTrue);
        expect(await downloads(nas, account, track), isFalse);
        await setRow(track, sizeBytes: size + 1);
        expect(await downloads(nas, account, track), isTrue);
        // Held against what the database said, not the length of the file.
        expect(await downloads(nas, account, track), isFalse);
      });

      test('$kind: a first size equal to the file keeps the copy', () async {
        final (nas, account, track) = kind == SourceKind.webdav
            ? await davSong()
            : await subSong();
        expect(await downloads(nas, account, track), isTrue);
        await setRow(track, sizeBytes: size);
        expect(await downloads(nas, account, track), isFalse);
        await setRow(track, sizeBytes: size + 1);
        expect(await downloads(nas, account, track), isTrue);
      });

      test('$kind: a first size unlike the file downloads once more', () async {
        final (nas, account, track) = kind == SourceKind.webdav
            ? await davSong()
            : await subSong();
        expect(await downloads(nas, account, track), isTrue);
        await setRow(track, sizeBytes: size + 1);
        expect(await downloads(nas, account, track), isTrue);
        expect(await downloads(nas, account, track), isFalse);
      });
    }

    test('another revision drops the copy', () async {
      final (nas, account, track) = await davSong();
      await setRow(track, revision: 'r1');
      expect(await downloads(nas, account, track), isTrue);
      await setRow(track, revision: 'r2');
      expect(await downloads(nas, account, track), isTrue);
      expect(await downloads(nas, account, track), isFalse);
    });

    test('an emptied revision keeps the copy and its stamp', () async {
      final (nas, account, track) = await davSong();
      await setRow(track, revision: 'r1');
      expect(await downloads(nas, account, track), isTrue);
      await setRow(track);
      expect(await downloads(nas, account, track), isFalse);
      await setRow(track, revision: 'r1');
      expect(await downloads(nas, account, track), isFalse);
      await setRow(track);
      expect(await downloads(nas, account, track), isFalse);
      await setRow(track, revision: 'r2');
      expect(await downloads(nas, account, track), isTrue);
    });

    test('a first revision downloads once more', () async {
      final (nas, account, track) = await davSong();
      expect(await downloads(nas, account, track), isTrue);
      await setRow(track, revision: 'r1');
      expect(await downloads(nas, account, track), isTrue);
      expect(await downloads(nas, account, track), isFalse);
    });

    test('a source that refreshes songs ignores the revision', () async {
      final (nas, account, track) = await subSong();
      await setRow(track, revision: 'tags1');
      expect(await downloads(nas, account, track), isTrue);
      await setRow(track, revision: 'tags2');
      expect(await downloads(nas, account, track), isFalse);
    });
  });

  test('a stored song is still refused like any other', () async {
    final (_, account, track) = await davSong();
    await play(account, track);
    Future<void> setRow({
      String? scanError,
      String status = TrackStatus.present,
    }) => (db.update(db.tracks)..where((t) => t.id.equals(track))).write(
      TracksCompanion(
        scanError: Value(scanError),
        status: Value(status),
        missingSince: Value(status == TrackStatus.missing ? 1 : null),
      ),
    );

    await setRow(scanError: 'cloud_gone');
    expect(await play(account, track, stores: false), isNull);
    await setRow(status: TrackStatus.missing);
    expect(await play(account, track, stores: false), isNull);
    await setRow();
    needsLogin.add(account.uid);
    expect(await play(account, track, stores: false), isNull);
  });

  test('a stored song plays to its end without a provider', () async {
    final (nas, account, track) = await davSong();
    await play(account, track);
    nas.asked.clear();

    final bodies = await play(
      account,
      track,
      opened: () async {
        sessions.reportAuthFailed(account.uid);
        needsLogin.clear();
        providers.clear();
      },
    );
    expect(bodies, [nas.files['a']]);
    expect(nas.asked, isEmpty);
  });

  test('another date of a file without an ETag replaces the copy', () async {
    final (nas, account, track) = await davSong(length: 1536 << 10);
    Map<String, String> dated(int year) => {
      'last-modified': HttpDate.format(DateTime.utc(year)),
      'date': HttpDate.format(DateTime.utc(2026)),
    };
    nas.headers = dated(2023);
    await play(account, track, ranges: ['bytes=0-99']);
    nas.headers = dated(2024);
    nas.asked.clear();

    await play(account, track, ranges: const []);
    // The check of the stored start stops short of a whole chunk; only a
    // song downloaded again asks for one.
    expect(nas.asked.map((r) => r.end), contains(limits.chunkBytes - 1));
  });

  test('a date made up for every answer leaves the copy whole', () async {
    final (nas, account, track) = await davSong();
    var second = 0;
    nas.stamp = () {
      final now = HttpDate.format(DateTime.utc(2026, 1, 1, 0, 0, second++));
      return {'last-modified': now, 'date': now};
    };
    expect(await play(account, track), [nas.files['a']]);
    expect(nas.asked.length, greaterThan(1));
    expect(whole(account), isTrue);
  });

  test('the last bytes are fetched below playback priority', () async {
    final (nas, account, track) = await davSong();
    await play(account, track, ranges: ['bytes=0-99']);
    expect(whole(account), isTrue);
    expect(nas.asked.last.priority, SourcePriority.scan);
    // Only what the player asked for says the server is there.
    final played = nas.asked.where(
      (r) => r.priority == SourcePriority.playback,
    );
    expect(reachable, hasLength(played.length));
  });

  for (final (name, error) in [
    ('401', const SourceError(SourceErrorKind.authFailed, statusCode: 401)),
    ('403', const SourceError(SourceErrorKind.authFailed, statusCode: 403)),
    (
      'a gone song',
      const SourceError(SourceErrorKind.notFound, trackGone: true),
    ),
  ]) {
    test('$name on a background request changes nothing', () async {
      final nas = _Sub()
        ..files['a'] = _flac(size)
        ..backgroundFailure = error;
      providers['subsonic:alice'] = nas;
      final account = await addAccount(SourceKind.subsonic);
      final track = await addTrack(
        db,
        account.id,
        locator: 'a',
        status: TrackStatus.remote,
      );
      await play(account, track, ranges: ['bytes=0-99']);
      expect(nas.asked.last.priority, SourcePriority.scan);
      expect(whole(account), isFalse);
      expect(authFailed, isEmpty);
      final row = await (db.select(
        db.tracks,
      )..where((t) => t.id.equals(track))).getSingle();
      expect(row.scanError, isNull);
    });
  }

  for (final (name, answer)
      in <(String, Future<Result<bool, SourceError>> Function())>[
        ('refuses', () async => const Ok(false)),
        (
          'cannot answer',
          () async => const Err(SourceError(SourceErrorKind.unreachable)),
        ),
        ('stays silent', () => Completer<Result<bool, SourceError>>().future),
      ]) {
    test('a source that $name leaves the store empty', () async {
      final nas = _Keeping()..answer = answer;
      final (_, account, track) = await davSong(server: nas);
      expect(await play(account, track, stores: false), [nas.files['a']]);
      expect(nas.questions, 1);
      expect(store.lookup(keyOf(account, 'a')), isNull);
    });
  }

  test('a later refusal drops the copy that is playing to its end', () async {
    final nas = _Keeping();
    final (_, account, track) = await davSong(server: nas);
    await play(account, track);
    expect(whole(account), isTrue);
    nas.asked.clear();

    nas.answer = () async => const Ok(false);
    final bodies = await play(
      account,
      track,
      stores: false,
      opened: () => until(
        () => store.lookup(keyOf(account, 'a')) == null,
        what: 'the copy gone',
      ),
    );
    expect(bodies, [nas.files['a']]);
    expect(nas.asked, isEmpty);
    expect(store.lookup(keyOf(account, 'a')), isNull);
  });

  test('a stored copy stays when its source cannot be asked', () async {
    final nas = _Keeping();
    final (_, account, track) = await davSong(server: nas);
    await play(account, track);

    nas.answer = () async =>
        const Err(SourceError(SourceErrorKind.unreachable));
    await play(account, track);
    expect(nas.questions, 2);
    expect(whole(account), isTrue);

    network.current = NetworkCostLevel.offline;
    nas.answer = () async => const Ok(false);
    await play(account, track);
    expect(nas.questions, 2);
    expect(whole(account), isTrue);
  });

  group('a stored copy the player could not use', () {
    File dataFile() =>
        Directory('${dir.path}/stream')
            .listSync(recursive: true)
            .whereType<File>()
            .singleWhere((f) => f.path.endsWith('.data'));

    Future<void> getCut(Uri uri) async {
      try {
        await _get(uri, null);
      } on HttpException {
        // The body ends short of its length.
      }
    }

    test(
      'rubbish with a good start is dropped once and fetched again',
      () async {
        final (nas, account, track) = await davSong();
        await play(account, track);
        dataFile().writeAsBytesSync([...text('fLaC'), ...zeros(size - 4)]);
        await play(account, track);
        nas.asked.clear();

        final uri = await urlOf(account, track);
        expect(cloud.dropCached(uri), isTrue);
        expect(store.lookup(keyOf(account, 'a')), isNull);
        expect(cloud.dropCached(uri), isFalse);
        expect(await play(account, track), [nas.files['a']]);
        expect(nas.asked, isNotEmpty);
      },
    );

    test(
      'a read that fails mid song is blamed, but not on the reload',
      () async {
        final (_, account, track) = await davSong();
        await play(account, track);
        final uri = await urlOf(account, track);

        final leave = Completer<void>();
        expect(
          await cloud.openOptionsFor(uri, abandoned: leave.future),
          isNotNull,
        );
        final session = cloud
            .lookup(canonicalCloudProxyUrl(uri)!)!
            .cacheSession!;
        dataFile().writeAsBytesSync(const []);
        await getCut(uri);
        expect(session.broken, isTrue);
        expect(await cloud.failureOf(uri), isNotNull);
        expect(cloud.dropCached(uri), isTrue);
        // Ended, so the reload cannot join it.
        expect(cloud.lookup(canonicalCloudProxyUrl(uri)!), isNull);

        // The same URL again, with the first playback still counted.
        final again = Completer<void>();
        expect(
          await cloud.openOptionsFor(uri, abandoned: again.future),
          isNotNull,
        );
        final reload = cloud
            .lookup(canonicalCloudProxyUrl(uri)!)!
            .cacheSession!;
        expect(reload, isNot(same(session)));
        await _get(uri, null);
        await until(() => whole(account), what: 'the new copy');
        await store.settle();
        dataFile().writeAsBytesSync(const []);
        await getCut(uri);
        expect(reload.broken, isTrue);
        expect(cloud.dropCached(uri), isFalse);
        leave.complete();
        again.complete();
      },
    );

    test('the reload without a network fails once', () async {
      final (nas, account, track) = await davSong();
      await play(account, track);
      await play(account, track);
      final uri = await urlOf(account, track);
      nas.failure = const SourceError(SourceErrorKind.unreachable);

      expect(cloud.dropCached(uri), isTrue);
      expect(await play(account, track, stores: false), isNull);
      expect(await cloud.failureOf(uri), isNotNull);
      expect(cloud.dropCached(uri), isFalse);
    });

    test(
      'a copy left half stored is blamed, one just fetched is not',
      () async {
        final (_, account, track) = await davSong(length: 2560 << 10);
        await play(account, track, ranges: ['bytes=0-${(1280 << 10) - 1}']);
        final uri = await urlOf(account, track);
        expect(cloud.dropCached(uri), isFalse);
        await play(account, track, ranges: const []);
        expect(cloud.dropCached(uri), isTrue);
      },
    );

    /// Puts a page where the format of the stored file is read.
    void spoilStart() {
      final file = dataFile();
      file.writeAsBytesSync(file.readAsBytesSync()..setAll(0, text('<html>')));
    }

    for (final upstreamToo in [false, true]) {
      test('a half stored copy with a bad start is read from upstream in the '
          'same open (upstream bad: $upstreamToo)', () async {
        const length = 2560 << 10;
        final (nas, account, track) = await davSong(length: length);
        await play(account, track, ranges: ['bytes=0-${(1280 << 10) - 1}']);
        spoilStart();
        if (upstreamToo) nas.files['a']!.setAll(0, text('<html>'));
        nas.asked.clear();

        final bodies = await play(account, track, stores: !upstreamToo);
        final failure = await cloud.failureOf(await urlOf(account, track));
        if (upstreamToo) {
          expect(bodies, isNull);
          expect(failure?.cause, RemoteFailureCause.formatUnsupported);
        } else {
          expect(bodies, [nas.files['a']]);
          expect(failure, isNull);
          expect(whole(account, length: length), isTrue);
        }
        expect(nas.asked.where((r) => r.start == 0), hasLength(1));
      });
    }

    test('a failure on record blames the failure, not the copy', () async {
      final (nas, account, track) = await davSong();
      await play(account, track);
      await play(account, track);
      final uri = await urlOf(account, track);
      nas.files['b'] = _flac(size);
      final other = await addTrack(db, account.id, locator: 'b');
      await play(account, other, locator: 'b');
      await play(account, other, locator: 'b');
      needsLogin.add(account.uid);
      expect(await play(account, track, stores: false), isNull);
      needsLogin.clear();

      expect(cloud.dropCached(uri), isFalse);
      expect(whole(account), isTrue);
      // The same but for the failure.
      expect(cloud.dropCached(await urlOf(account, other)), isTrue);
    });

    test('an account signed out or removed keeps its own message', () async {
      final (_, account, track) = await davSong();
      await play(account, track);
      await play(account, track);
      final uri = await urlOf(account, track);
      // The same song of an account that stays.
      providers['webdav:bob'] = _Dav()..files['a'] = _flac(size);
      final bob = await addAccount(SourceKind.webdav, user: 'bob');
      final kept = await addTrack(db, bob.id, locator: 'a');
      await play(bob, kept);
      await play(bob, kept);

      needsLogin.add(account.uid);
      expect(cloud.dropCached(uri), isFalse);
      needsLogin.clear();
      await (db.update(db.sources)..where((s) => s.id.equals(account.id)))
          .write(const SourcesCompanion(deletedAt: Value(1)));
      await until(() => sessions.live(account.uid) == null, what: 'removal');
      expect(cloud.dropCached(uri), isFalse);
      expect(cloud.dropCached(await urlOf(bob, kept)), isTrue);
    });

    test('only the latest URLs are remembered', () async {
      final (nas, account, track) = await davSong();
      await play(account, track);
      await play(account, track);
      final uri = await urlOf(account, track);
      var latest = uri;
      for (var i = 0; i < 16; i++) {
        nas.files['s$i'] = _flac(size);
        final other = await addTrack(db, account.id, locator: 's$i');
        await play(account, other, locator: 's$i');
        await play(account, other, locator: 's$i');
        latest = await urlOf(account, other);
      }
      expect(cloud.dropCached(uri), isFalse);
      expect(cloud.dropCached(latest), isTrue);
    });
  });

  group('songs of an account', () {
    Future<void> update(_Account account, SourcesCompanion change) =>
        (db.update(
          db.sources,
        )..where((s) => s.id.equals(account.id))).write(change);

    /// The app is closed; [change] is written; it starts again.
    Future<void> restart(Future<void> Function() change) async {
      await cloud.close();
      await sessions.close();
      await store.close();
      await change();
      sessions = watchAccounts();
      store = await openStore();
    }

    test('stay through a new password', () async {
      final (_, account, track) = await davSong();
      await play(account, track);
      var dropped = false;
      addTearDown(sessions.addDropListener((_) => dropped = true));
      await update(
        account,
        SourcesCompanion(
          configJson: Value(cloudConfig('{}', {'password': 'new'})),
        ),
      );
      await until(() => dropped, what: 'the new login');
      await pumpEventQueue();
      await store.settle();
      expect(whole(account), isTrue);
    });

    test('go when the account is removed', () async {
      final (_, account, track) = await davSong();
      await play(account, track);
      await update(account, const SourcesCompanion(deletedAt: Value(1)));
      await until(() => !whole(account), what: 'the songs gone');
    });

    test('go when the account signs in another user', () async {
      final (_, account, track) = await davSong();
      await play(account, track);
      await update(account, const SourcesCompanion(account: Value('bob')));
      await until(() => !whole(account), what: 'the songs gone');
    });

    for (final (name, change) in [
      ('removed', const SourcesCompanion(deletedAt: Value(1))),
      ('given another user', const SourcesCompanion(account: Value('bob'))),
    ]) {
      test('go at the next start when it was $name', () async {
        final (_, account, track) = await davSong();
        await play(account, track);
        await restart(() => update(account, change));
        expect(whole(account), isTrue);
        cloud = playback();
        await until(() => !whole(account), what: 'the songs gone');
      });
    }

    test('stay while the accounts were not read', () async {
      final (_, account, track) = await davSong();
      await play(account, track);
      await restart(() async {});
      // Closed before its first answer: the list is empty, and unknown.
      await sessions.close();
      cloud = playback();
      await pumpEventQueue();
      await store.settle();
      expect(sessions.liveUids, isNull);
      expect(whole(account), isTrue);
    });
  });

  test(
    'a song opened during the scan is not stored, the next one is',
    () async {
      await cloud.close();
      await store.close();
      final scan = Completer<void>();
      addTearDown(() {
        if (!scan.isCompleted) scan.complete();
      });
      store = StreamStore(
        Directory('${dir.path}/stream'),
        freeSpace: (_) async => null,
        pause: (step) => step == 'scan' ? scan.future : Future.value(),
      );
      cloud = playback();
      final (nas, account, track) = await davSong();

      expect(await play(account, track, stores: false), [nas.files['a']]);
      expect(
        Directory('${dir.path}/stream').listSync().whereType<Directory>(),
        isEmpty,
      );

      scan.complete();
      await store.ready;
      await play(account, track);
      expect(whole(account), isTrue);
    },
  );

  /// The app's own providers over the accounts of this test.
  Future<(ProviderContainer, MemorySettingsStore)> app({int mb = 1024}) async {
    // The folder of the store made in setUp is another one.
    await cloud.close();
    await store.close();
    final settings = MemorySettingsStore();
    await writeSetting(settings, streamCacheMbSetting, mb);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appPathsProvider.overrideWithValue(TestAppPaths.under(dir)),
        settingsStoreProvider.overrideWithValue(settings),
        networkCostProvider.overrideWithValue(network),
        cloudAccountSessionsProvider.overrideWithValue(sessions),
      ],
    );
    addTearDown(container.dispose);
    store = container.read(streamStoreProvider);
    cloud = container.read(cloudPlaybackProvider);
    await store.ready;
    return (container, settings);
  }

  group('the next song', () {
    late ManualOpenClock ahead;
    late NextFiller filler;

    setUp(() async {
      await cloud.close();
      ahead = ManualOpenClock();
      filler = NextFiller(allowed: () => true, clock: ahead);
      cloud = playback(filler: filler);
    });
    tearDown(() => filler.close());

    /// Opens the song as the engine does for the next one, asking no byte,
    /// and lets the download run.
    Future<(Uri, Completer<void>)> openNext(_Account account, int track) async {
      final uri = await urlOf(account, track);
      final leave = Completer<void>();
      expect(
        await cloud.openOptionsFor(uri, abandoned: leave.future),
        isNotNull,
      );
      final session = cloud.lookup(canonicalCloudProxyUrl(uri)!)!.cacheSession!;
      ahead.advance(filler.settle);
      await until(() => session.fillTried, what: 'the download');
      await store.settle();
      return (uri, leave);
    }

    test('is downloaded ahead and then needs no request', () async {
      final (nas, account, track) = await davSong();
      final (uri, leave) = await openNext(account, track);
      expect(whole(account), isTrue);
      expect(nas.asked.last.priority, SourcePriority.scan);
      nas.asked.clear();
      expect(await _get(uri, null), nas.files['a']);
      expect(nas.asked, isEmpty);
      leave.complete();
    });

    for (final (name, error) in [
      ('401', const SourceError(SourceErrorKind.authFailed, statusCode: 401)),
      ('403', const SourceError(SourceErrorKind.authFailed, statusCode: 403)),
      (
        'a gone song',
        const SourceError(SourceErrorKind.notFound, trackGone: true),
      ),
      ('429', const SourceError(SourceErrorKind.rateLimited, statusCode: 429)),
      ('a lost network', const SourceError(SourceErrorKind.unreachable)),
    ]) {
      test('that fails with $name changes nothing and still plays', () async {
        final nas = _Sub()
          ..files['a'] = _flac(size)
          ..backgroundFailure = error;
        providers['subsonic:alice'] = nas;
        final account = await addAccount(SourceKind.subsonic);
        final track = await addTrack(
          db,
          account.id,
          locator: 'a',
          status: TrackStatus.remote,
        );
        Future<Object> row() => (db.select(
          db.tracks,
        )..where((t) => t.id.equals(track))).getSingle();
        final before = await row();
        final (uri, leave) = await openNext(account, track);
        expect(nas.asked.last.priority, SourcePriority.scan);
        expect(whole(account), isFalse);
        expect(await _get(uri, null), nas.files['a']);
        expect(await cloud.failureOf(uri), isNull);
        expect(authFailed, isEmpty);
        expect(await row(), before);
        leave.complete();
      });
    }
  });

  test('a new limit never rebuilds the playback or its store', () async {
    final (container, settings) = await app(mb: 0);
    final first = cloud;
    expect(cloud.store, same(store));
    final (nas, account, track) = await davSong();

    Future<void> setMb(int mb) async {
      await writeSetting(settings, streamCacheMbSetting, mb);
      await pumpEventQueue();
      await store.settle();
      expect(container.read(streamStoreProvider), same(store));
      expect(container.read(cloudPlaybackProvider), same(first));
    }

    // Off: the song plays and no folder of the account is made for it.
    nas.asked.clear();
    expect(await play(account, track, stores: false), [nas.files['a']]);
    expect(store.totalBytes, 0);
    expect(store.root.listSync().whereType<Directory>(), isEmpty);

    await setMb(1024);
    expect(await play(account, track), [nas.files['a']]);
    expect(whole(account), isTrue);

    await setMb(512);
    expect(whole(account), isTrue);

    // Turned off while the song plays from the copy: it is heard to its end.
    nas.asked.clear();
    final heard = await play(
      account,
      track,
      stores: false,
      opened: () => setMb(0),
    );
    expect(heard, [nas.files['a']]);
    expect(nas.asked, isEmpty);
    expect(store.totalBytes, 0);
  });

  test('the next song is stored after the system cleared the cache', () async {
    await app();
    final (_, account, track) = await davSong();
    await play(account, track);
    await store.root.delete(recursive: true);

    await play(account, track);
    expect(whole(account), isTrue);
  });
}
