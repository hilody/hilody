import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/cloud/browse/browse_track_writer.dart';
import 'package:hilody/src/library/data/cloud/subsonic/subsonic_cover_import.dart';
import 'package:hilody/src/library/data/cloud/subsonic/subsonic_song_refresh.dart';
import 'package:hilody/src/library/data/scan/native_cover_import.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/scan/scan_versions.dart';
import 'package:hilody/src/library/domain/tags/extra_tags.dart';
import 'package:hilody/src/media/domain/cover_colors.dart' as media;
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_client.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_provider.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:logging/logging.dart';

import '../../../database/support/test_db.dart';
import '../../../storage/subsonic/server.dart';

import '../../../support/test_cloud_connections.dart';

class _Importer implements CoverImporter {
  _Importer({this.colors, this.error});
  final media.CoverColors? colors;
  final Object? error;
  String? pathUsed;
  List<int>? bytes;
  @override
  Future<CoverImportResult> import({
    required String path,
    required String outDir,
    Object? crop,
  }) async {
    pathUsed = path;
    bytes = await File(path).readAsBytes();
    if (error != null) throw error!;
    return CoverImportResult.done(key: 'new-key', colors: colors);
  }
}

class _Offline extends SourceHttpClient {
  _Offline(this.reason);
  final SourceNetErrorKind reason;
  Duration? timeout;
  SourceRequest? sent;
  @override
  Future<Result<SourceResponse, SourceNetError>> send(
    SourceRequest request, {
    CancelToken? cancel,
    Duration? deadline,
    int? maxBytes,
    bool deadlineIncludesQueue = false,
  }) async {
    sent = request;
    timeout = deadline;
    return Err(SourceNetError(reason));
  }
}

void main() {
  late AppDatabase db;
  late Server server;
  late int id, source;
  late Map<String, Object> song;
  late _Importer importer;
  late SubsonicSongRefresh refresh;
  late SubsonicProvider? provider;
  late List<String> failures;
  int? code;
  Future<Track> track(int trackId) =>
      (db.select(db.tracks)..where((t) => t.id.equals(trackId))).getSingle();
  Future<int> updates() async =>
      (await db.customSelect('SELECT count(*) AS n FROM writes').getSingle())
          .read<int>('n');

  setUp(() async {
    db = openTestDb();
    addTearDown(db.close);
    source = await addSource(db, kind: SourceKind.subsonic, uid: 'account');
    id = await addTrack(
      db,
      source,
      locator: 'abc',
      status: TrackStatus.remote,
      now: 123,
    );
    await db.customStatement('UPDATE tracks SET in_library=1');
    await db.customStatement('CREATE TEMP TABLE writes (id INTEGER)');
    await db.customStatement(
      'CREATE TEMP TRIGGER count_changes AFTER UPDATE ON tracks BEGIN INSERT INTO writes VALUES (NEW.id); END',
    );
    code = null;
    failures = [];
    song = {
      'id': 'abc',
      'title': 'Fresh',
      'artist': 'Alice',
      'album': 'Album',
      'albumArtists': [
        {'name': 'Bob'},
      ],
      'genres': [
        {'value': 'Folk'},
      ],
      'contributors': [
        {
          'role': 'composer',
          'artist': {'name': 'Eve'},
        },
      ],
    };
    server = Server();
    await server.start((r) {
      if (r.uri.path.endsWith('getCoverArt.view')) {
        r.response
          ..headers.set('content-type', 'image/png')
          ..add([137, 80, 78, 71]);
      } else if (code == 401) {
        r.response.statusCode = 401;
      } else {
        respond(r, code: code, data: {'song': song});
      }
    });
    importer = _Importer();
    provider = server.provider;
    refresh = SubsonicSongRefresh(
      db,
      traitsOf: testTraitsOf,
      providerFor: (uid) => uid == 'account' ? provider : null,
      reportAuthFailed: (uid) async {
        failures.add(uid);
      },
      covers: SubsonicCoverImport(db, 'unused', importer: importer),
    );
  });

  test(
    'single flight updates tags once and identical refresh writes nothing',
    () async {
      await db.customStatement('UPDATE tracks SET rating=73');
      final before = await updates();
      await Future.wait([refresh.refresh(id), refresh.refresh(id)]);
      expect(server.requests.single.uri.path, endsWith('getSong.view'));
      expect(server.params.single['id'], 'abc');
      expect(await updates(), before + 1);
      final t = await track(id);
      expect(
        [t.title, t.artist, t.albumArtist, t.genre, t.composer, t.relPath],
        ['Fresh', 'Alice', 'Bob', 'Folk', 'Eve', ''],
      );
      expect(
        [t.inLibrary, t.lib, t.rating, t.addedAt, t.status],
        [1, 1, 73, 123, 'remote'],
      );
      expect((await db.select(db.trackArtists).get()).length, 1);
      expect(t.revision, isNotNull);
      await refresh.refresh(id);
      expect(server.requests, hasLength(2));
      expect(await updates(), before + 1);
      song['title'] = 'New';
      await refresh.refresh(id);
      expect((await track(id)).title, 'New');
      expect(await updates(), before + 2);
    },
  );

  test(
    'gone song remains in library through GC and recovers on unchanged tags',
    () async {
      await refresh.refresh(id);
      code = 70;
      await refresh.refresh(id);
      final t = await track(id);
      expect([t.scanError, t.lib, t.status], ['cloud_gone', 1, 'remote']);
      await collectOrphanTracks(db, now: t.updatedAt + remoteGraceMs + 1);
      expect((await track(id)).lib, 1);
      code = null;
      await refresh.refresh(id);
      expect((await track(id)).scanError, isNull);
    },
  );

  test('changed artwork imports once for matching source and cleans temporary file', () async {
    final other = await addTrack(db, source, locator: 'other');
    final foreign = await addTrack(
      db,
      await addSource(db, kind: SourceKind.subsonic),
      locator: 'other',
    );
    for (final i in [id, other, foreign]) {
      await upsertTrackDetails(
        db,
        TrackDetailsCompanion(
          trackId: Value(i),
          coverSrc: Value(i == id ? 'old' : 'album'),
        ),
      );
    }
    song['coverArt'] = 'album';
    await refresh.refresh(id);
    expect(server.params.last['id'], 'album');
    expect(importer.bytes, [137, 80, 78, 71]);
    expect(File(importer.pathUsed!).existsSync(), false);
    expect((await track(id)).coverKey, 'new-key');
    expect((await track(other)).coverScanVersion, coverPassVersion);
    expect((await track(foreign)).coverKey, isNull);
    song.remove('coverArt');
    await refresh.refresh(id);
    expect((await track(id)).coverKey, isNull);
    expect(server.requests, hasLength(3));
  });

  for (final error in [40, 401]) {
    test('auth error $error reports account without writes', () async {
      code = error;
      await refresh.refresh(id);
      expect(failures, ['account']);
      expect(await updates(), 0);
    });
  }
  for (final kind in [
    SourceNetErrorKind.timeout,
    SourceNetErrorKind.unreachable,
    SourceNetErrorKind.cancelled,
  ]) {
    test('$kind leaves track unchanged', () async {
      final http = _Offline(kind);
      addTearDown(http.close);
      provider = SubsonicProvider(
        SubsonicClient.login(http, server.address, 'u', 'p'),
      );
      await refresh.refresh(id);
      expect(http.sent?.priority, SourcePriority.scan);
      expect(http.timeout, const Duration(seconds: 10));
      expect(await updates(), 0);
      expect(failures, isEmpty);
    });
  }
  test('skip signed out, cancelled, deleted, and unrelated sources', () async {
    provider = null;
    await refresh.refresh(id);
    provider = server.provider;
    await refresh.refresh(id, cancel: CancelToken()..cancel());
    await db.customStatement('UPDATE sources SET deleted_at=123');
    await refresh.refresh(id);
    await refresh.refresh(
      await addTrack(db, await addSource(db), locator: 'local'),
    );
    expect(server.requests, isEmpty);
  });
  test("concurrent artwork imports share one download per account", () async {
    await upsertTrackDetails(
      db,
      TrackDetailsCompanion(trackId: Value(id), coverSrc: const Value("album")),
    );
    await Future.wait([
      for (var i = 0; i < 2; i++)
        refresh.covers.load(source, "album", provider!, CancelToken()),
    ]);
    expect(server.requests, hasLength(1));
    expect((await track(id)).coverKey, "new-key");
  });

  test('applies custom read rules when rebuilding refreshed tags', () async {
    song['artist'] = 'Alpha | Beta';
    song['artists'] = [
      {'name': 'Alpha | Beta'},
    ];
    song['albumArtists'] = [
      {'name': 'Duo/Band'},
    ];
    final customRefresh = SubsonicSongRefresh(
      db,
      traitsOf: testTraitsOf,
      providerFor: (uid) => uid == 'account' ? provider : null,
      reportAuthFailed: (_) async {},
      covers: SubsonicCoverImport(db, 'unused', importer: importer),
      readRules: () => LibraryReadRules(
        separators: const [';', '|'],
        keepWhole: const ['Duo/Band'],
      ),
    );
    await customRefresh.refresh(id);
    expect((await db.select(db.trackArtists).get()).map((r) => r.artistName), [
      'Alpha',
      'Beta',
    ]);
    expect(
      (await db.select(db.trackAlbumArtists).get()).map((r) => r.artistName),
      ['Duo/Band'],
    );
  });

  test(
    'notifies artist and genre streams after refreshing track names',
    () async {
      await refresh.refresh(id);
      final artistEmissions = <List<String>>[];
      final genreEmissions = <List<String>>[];
      final aSub = db
          .select(db.trackArtists)
          .watch()
          .listen(
            (rows) => artistEmissions.add([for (final r in rows) r.artistName]),
          );
      final gSub = db
          .select(db.trackGenres)
          .watch()
          .listen(
            (rows) => genreEmissions.add([for (final r in rows) r.genreName]),
          );
      addTearDown(aSub.cancel);
      addTearDown(gSub.cancel);
      await pumpEventQueue();
      expect(artistEmissions.last, ['Alice']);
      expect(genreEmissions.last, ['Folk']);

      song['artist'] = 'Charlie';
      song['genres'] = [
        {'value': 'Jazz'},
      ];
      await refresh.refresh(id);
      await pumpEventQueue();
      expect(artistEmissions.last, ['Charlie']);
      expect(genreEmissions.last, ['Jazz']);
    },
  );

  test('a server that sends only id and title still writes changes', () async {
    song = {'id': 'abc', 'title': 'Fresh'};
    await refresh.refresh(id);
    expect((await track(id)).revision, isNotNull);
    song['title'] = 'New';
    await refresh.refresh(id);
    expect((await track(id)).title, 'New');
  });

  test('a song of a source that cannot refresh is never asked', () async {
    final dav = await addTrack(
      db,
      await addSource(db, kind: SourceKind.webdav),
      locator: 'a.mp3',
    );
    final asked = <String>[];
    await SubsonicSongRefresh(
      db,
      traitsOf: testTraitsOf,
      providerFor: (uid) {
        asked.add(uid);
        return null;
      },
      reportAuthFailed: (_) async {},
      covers: SubsonicCoverImport(db, 'unused', importer: importer),
    ).refresh(dav);
    expect(asked, isEmpty);
  });

  test('a cover the server refuses stays inside the importer', () async {
    final logs = <LogRecord>[];
    final sub = Logger.root.onRecord.listen(logs.add);
    addTearDown(sub.cancel);
    final http = _Offline(SourceNetErrorKind.timeout);
    addTearDown(http.close);
    await SubsonicCoverImport(db, 'unused', importer: importer).load(
      source,
      'art-1',
      SubsonicProvider(SubsonicClient.login(http, server.address, 'u', 'p')),
      CancelToken(),
    );
    expect((await track(id)).coverKey, isNull);
    expect(logs.where((r) => r.level == Level.WARNING).map((r) => r.message), [
      'subsonic cover import failed (SourceError)',
    ]);
  });

  test('SubsonicCoverImport persists extracted cover colors', () async {
    await upsertTrackDetails(
      db,
      TrackDetailsCompanion(trackId: Value(id), coverSrc: const Value('art-1')),
    );
    final colored = _Importer(
      colors: const media.CoverColors(
        seed: 0xFF112233,
        palette: [0xFF112233, 0xFF445566],
      ),
    );
    await SubsonicCoverImport(
      db,
      'unused',
      importer: colored,
    ).load(source, 'art-1', server.provider, CancelToken());
    expect((await track(id)).coverKey, 'new-key');
    final stored = await coverColorsFor(db, 'new-key');
    expect(stored, isNotNull);
    expect(stored!.seed, 0xFF112233);
    expect(stored.colors, [0xFF112233, 0xFF445566]);
    expect(stored.version, media.coverColorsVersion);
  });

  test('SubsonicCoverImport logs operational exceptions by type and rethrows programming errors', () async {
    final logs = <LogRecord>[];
    final sub = Logger.root.onRecord.listen(logs.add);
    addTearDown(sub.cancel);

    await SubsonicCoverImport(
      db,
      'unused',
      importer: _Importer(error: const FileSystemException('secret-path')),
    ).load(source, 'art-1', server.provider, CancelToken());
    expect(
      logs.any(
        (r) =>
            r.message.contains('FileSystemException') &&
            !r.message.contains('secret-path'),
      ),
      isTrue,
    );

    await expectLater(
      SubsonicCoverImport(
        db,
        'unused',
        importer: _Importer(error: StateError('bug')),
      ).load(source, 'art-1', server.provider, CancelToken()),
      throwsStateError,
    );
  });

  test(
    'unchanged revision still imports missing artwork when cover_key is null',
    () async {
      song['coverArt'] = 'art-same';
      final failingRefresh = SubsonicSongRefresh(
        db,
        traitsOf: testTraitsOf,
        providerFor: (uid) => uid == 'account' ? provider : null,
        reportAuthFailed: (_) async {},
        covers: SubsonicCoverImport(
          db,
          'unused',
          importer: _Importer(error: const FileSystemException('transient')),
        ),
      );
      await failingRefresh.refresh(id);
      expect((await track(id)).coverKey, isNull);
      expect((await track(id)).revision, isNotNull);

      await refresh.refresh(id);
      expect((await track(id)).coverKey, 'new-key');
    },
  );

  test('refresh runs library album grouping pass for old and new albums when album changes', () async {
    final passedKeys = <Set<String>>[];
    final groupingRefresh = SubsonicSongRefresh(
      db,
      traitsOf: testTraitsOf,
      providerFor: (uid) => uid == 'account' ? provider : null,
      reportAuthFailed: (_) async {},
      covers: SubsonicCoverImport(db, 'unused', importer: importer),
      runLibraryPasses: (keys) async => passedKeys.add(keys),
    );

    song['album'] = 'First Album';
    await groupingRefresh.refresh(id);
    expect(passedKeys.last, contains(groupKey('First Album')));

    song['album'] = 'Second Album';
    await groupingRefresh.refresh(id);
    expect(
      passedKeys.last,
      containsAll([groupKey('First Album'), groupKey('Second Album')]),
    );
  });

  Future<
    ({
      SubsonicSongRefresh refresher,
      Completer<void> started,
      Completer<void> release,
      SubsonicProvider heldProvider,
      void Function(SubsonicProvider? provider) replace,
    })
  >
  makeHeld({int? errorCode, required String title, String? coverArt}) async {
    final started = Completer<void>();
    final release = Completer<void>();
    final httpServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final http = SourceHttpClient();
    addTearDown(() async {
      if (!release.isCompleted) release.complete();
      http.close();
      await httpServer.close(force: true);
    });
    httpServer.listen((r) async {
      if (r.uri.path.endsWith('getSong.view')) {
        if (!started.isCompleted) started.complete();
        await release.future;
        respond(
          r,
          code: errorCode,
          data: {
            'song': {
              'id': 'abc',
              'title': title,
              'artist': 'Alice',
              'coverArt': ?coverArt,
            },
          },
        );
      } else if (r.uri.path.endsWith('getCoverArt.view')) {
        r.response
          ..headers.set('content-type', 'image/png')
          ..add([137, 80, 78, 71]);
      } else {
        respond(r);
      }
      await r.response.close();
    });
    final addr =
        (SourceAddress.parse(
              'http://127.0.0.1:${httpServer.port}/music',
            ) as Ok).value
            as SourceAddress;
    final heldProvider = SubsonicProvider(
      SubsonicClient.login(http, addr, 'u', 'p'),
    );
    SubsonicProvider? current = heldProvider;
    final refresher = SubsonicSongRefresh(
      db,
      traitsOf: testTraitsOf,
      providerFor: (uid) => uid == 'account' ? current : null,
      reportAuthFailed: (_) async {},
      covers: SubsonicCoverImport(db, 'unused', importer: importer),
    );
    return (
      refresher: refresher,
      started: started,
      release: release,
      heldProvider: heldProvider,
      replace: (SubsonicProvider? provider) => current = provider,
    );
  }

  for (final removed in [true, false]) {
    for (final errorCode in [null, 70]) {
      final change = removed ? 'removed' : 'edited';
      test(
        'nothing is written after the account was $change while '
        'getSong ${errorCode == null ? 'answered' : 'reported it gone'}',
        () async {
          final held = await makeHeld(errorCode: errorCode, title: 'Late');
          final before = await track(id);
          final writes = await updates();
          final run = held.refresher.refresh(id);
          await held.started.future;
          held.replace(removed ? null : server.provider);
          held.release.complete();
          await run;
          final after = await track(id);
          expect(
            (after.title, after.revision, after.scanError),
            (before.title, before.revision, before.scanError),
          );
          expect(await updates(), writes);
        },
      );
    }
  }

  test('concurrent artwork import during getSong preserves both title edit and gone mark', () async {
    // 1. Hold getSong returning updated title 'Fresh'; while in flight, import
    //    artwork for the same track. Both title and cover_key must survive.
    await upsertTrackDetails(
      db,
      TrackDetailsCompanion(trackId: Value(id), coverSrc: const Value('art-1')),
    );
    final editRun = await makeHeld(title: 'Fresh', coverArt: 'art-1');
    final editFuture = editRun.refresher.refresh(id);
    await editRun.started.future;

    await editRun.refresher.covers.load(
      source,
      'art-1',
      editRun.heldProvider,
      CancelToken(),
    );
    expect((await track(id)).coverKey, 'new-key');

    editRun.release.complete();
    await editFuture;
    final afterEdit = await track(id);
    expect(afterEdit.title, 'Fresh');
    expect(afterEdit.coverKey, 'new-key');

    // 2. Hold getSong returning error 70; while in flight, populate cover_key.
    //    Both scan_error = 'cloud_gone' and the imported cover_key must survive.
    await (db.update(db.tracks)..where((t) => t.id.equals(id))).write(
      const TracksCompanion(coverKey: Value(null)),
    );
    final goneRun = await makeHeld(errorCode: 70, title: 'Fresh');
    final goneFuture = goneRun.refresher.refresh(id);
    await goneRun.started.future;

    await goneRun.refresher.covers.load(
      source,
      'art-1',
      goneRun.heldProvider,
      CancelToken(),
    );
    expect((await track(id)).coverKey, 'new-key');

    goneRun.release.complete();
    await goneFuture;
    final afterGone = await track(id);
    expect(afterGone.scanError, 'cloud_gone');
    expect(afterGone.coverKey, 'new-key');

    // 3. Genuine stale-version protection still rejects writes when revision
    //    changes concurrently while getSong is in flight.
    await (db.update(db.tracks)..where((t) => t.id.equals(id))).write(
      const TracksCompanion(scanError: Value(null), revision: Value('rev-old')),
    );
    final staleRun = await makeHeld(title: 'Stale Title');
    final staleFuture = staleRun.refresher.refresh(id);
    await staleRun.started.future;

    await (db.update(db.tracks)..where((t) => t.id.equals(id))).write(
      const TracksCompanion(
        title: Value('Newer Write'),
        revision: Value('rev-new'),
      ),
    );
    staleRun.release.complete();
    await staleFuture;
    expect((await track(id)).title, 'Newer Write');
  });

  group('ReplayGain synchronization', () {
    Future<TrackDetail?> details(int trackId) => (db.select(
      db.trackDetails,
    )..where((d) => d.trackId.equals(trackId))).getSingleOrNull();

    test('same revision with empty extra_tags writes ReplayGain and preserves cover_src without reloading cover', () async {
      song['coverArt'] = 'art-keep';
      song['replayGain'] = {
        'trackGain': -7.21,
        'trackPeak': 0.98,
        'albumGain': -6.83,
      };
      await refresh.refresh(id);
      final rev = (await track(id)).revision;
      expect(rev, isNotNull);
      expect((await track(id)).coverKey, 'new-key');
      final requestsBefore = server.requests.length;

      // Simulate legacy DB row that already has revision + cover_src + cover_key
      // but empty extra_tags.
      await upsertTrackDetails(
        db,
        TrackDetailsCompanion(trackId: Value(id), extraTags: const Value(null)),
      );
      expect((await details(id))!.extraTags, isNull);
      expect((await details(id))!.coverSrc, 'art-keep');

      await refresh.refresh(id);
      final after = await details(id);
      expect(after!.coverSrc, 'art-keep');
      final decoded = decodeExtraTags(after.extraTags);
      expect(decoded.rgTrackGain, -7.21);
      expect(decoded.rgTrackKind, ReplayGainKind.rg);
      expect(decoded.rgTrackPeak, 0.98);
      expect(decoded.rgAlbumGain, -6.83);
      expect(decoded.rgAlbumKind, ReplayGainKind.rg);
      // Only getSong ran; cover was already cached so getCoverArt did not run.
      expect(server.requests.length, requestsBefore + 1);
      expect(server.requests.last.uri.path, endsWith('getSong.view'));
    });

    test('same revision clears stale ReplayGain once and changed revision clears removed ReplayGain', () async {
      // 1. Server drops gain (changed revision) -> clears extra_tags to NULL.
      song['replayGain'] = {'trackGain': -7.21, 'albumGain': -6.83};
      await refresh.refresh(id);
      expect(
        decodeExtraTags((await details(id))!.extraTags).rgTrackGain,
        -7.21,
      );

      song.remove('replayGain');
      await refresh.refresh(id);
      final afterChanged = await details(id);
      expect(afterChanged?.extraTags, isNull);
      final revWithoutRg = (await track(id)).revision!;

      // 2. Inject stale RG while keeping the exact same revision R.
      await upsertTrackDetails(
        db,
        TrackDetailsCompanion(
          trackId: Value(id),
          extraTags: Value(encodeExtraTags(rgTrackGain: -7.0)),
        ),
      );
      final detailEvents = <String?>[];
      final sub =
          (db.select(db.trackDetails)..where((d) => d.trackId.equals(id)))
              .watchSingleOrNull()
              .listen((row) => detailEvents.add(row?.extraTags));
      addTearDown(sub.cancel);
      await pumpEventQueue();
      final eventsBefore = detailEvents.length;

      // Same revision refresh must clear stale RG once.
      await refresh.refresh(id);
      await pumpEventQueue();
      expect((await track(id)).revision, revWithoutRg);
      expect((await details(id))?.extraTags, isNull);
      expect(detailEvents.length, eventsBefore + 1);

      // Second identical refresh writes and notifies nothing.
      await refresh.refresh(id);
      await pumpEventQueue();
      expect(detailEvents.length, eventsBefore + 1);
    });

    test('preserves description in extra_tags across same-revision and changed-revision ReplayGain updates', () async {
      // Seed revision with RG, then replace extra_tags with description-only
      // so the next refresh exercises the same-revision branch.
      song['replayGain'] = {'trackGain': -5.25};
      await refresh.refresh(id);
      final revWithRg = (await track(id)).revision!;
      await upsertTrackDetails(
        db,
        TrackDetailsCompanion(
          trackId: Value(id),
          extraTags: Value(encodeExtraTags(description: 'Live session')),
        ),
      );

      // Same revision + server has RG -> merges RG, keeps description.
      await refresh.refresh(id);
      expect((await track(id)).revision, revWithRg);
      var decoded = decodeExtraTags((await details(id))!.extraTags);
      expect(decoded.description, 'Live session');
      expect(decoded.rgTrackGain, -5.25);

      // Same revision where DB had stale RG -> updates RG, keeps description.
      await upsertTrackDetails(
        db,
        TrackDetailsCompanion(
          trackId: Value(id),
          extraTags: Value(
            encodeExtraTags(description: 'Live session', rgTrackGain: -9.0),
          ),
        ),
      );
      await refresh.refresh(id);
      expect((await track(id)).revision, revWithRg);
      decoded = decodeExtraTags((await details(id))!.extraTags);
      expect(decoded.description, 'Live session');
      expect(decoded.rgTrackGain, -5.25);

      // Changed revision + server drops RG -> clears RG, keeps description.
      song.remove('replayGain');
      await refresh.refresh(id);
      expect((await track(id)).revision, isNot(revWithRg));
      decoded = decodeExtraTags((await details(id))!.extraTags);
      expect(decoded.description, 'Live session');
      expect(decoded.rgTrackGain, isNull);
    });

    test('refresh followed by stale browse cache ensureTrack and two refreshes keeps ReplayGain cleared', () async {
      await addMount(db, source, root: 'https://sub.example');
      song['replayGain'] = {'trackGain': -7.0};
      await refresh.refresh(id);
      final oldRev = (await track(id)).revision!;
      expect(decodeExtraTags((await details(id))!.extraTags).rgTrackGain, -7.0);

      // Server removes RG; getSong writes new revision R and clears extra_tags.
      song.remove('replayGain');
      await refresh.refresh(id);
      final newRev = (await track(id)).revision!;
      expect(newRev, isNot(oldRev));
      expect((await details(id))?.extraTags, isNull);

      final detailEvents = <String?>[];
      final sub =
          (db.select(db.trackDetails)..where((d) => d.trackId.equals(id)))
              .watchSingleOrNull()
              .listen((row) => detailEvents.add(row?.extraTags));
      addTearDown(sub.cancel);
      await pumpEventQueue();
      final eventsBefore = detailEvents.length;

      // Stale browse cache item (oldRev + -7 dB) must not backfill RG.
      final writer = BrowseTrackWriter(db, traitsOf: testTraitsOf);
      await writer.ensureTrack('account', [
        CloudSongItem(
          accountUid: 'account',
          locator: 'abc',
          relPath: '',
          revision: oldRev,
          serverTags: const CloudSongTags(title: 'Fresh', rgTrackGain: -7.0),
        ),
      ]);
      await pumpEventQueue();
      expect((await details(id))?.extraTags, isNull);
      expect(detailEvents.length, eventsBefore);

      // Two subsequent refreshes leave extra_tags NULL and emit no updates.
      await refresh.refresh(id);
      await refresh.refresh(id);
      await pumpEventQueue();
      expect((await details(id))?.extraTags, isNull);
      expect(detailEvents.length, eventsBefore);
    });
  });
}
