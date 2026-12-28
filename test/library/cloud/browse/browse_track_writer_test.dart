import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart'
    show ApplyInterceptor, QueryExecutor, QueryInterceptor, Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/ui/cloud/folder/folder_cloud_row.dart';
import 'package:hilody/src/library/domain/cloud/browse/browse_result.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/database/database.dart' hide TrackEdits;
import 'package:hilody/src/database/remote_library_folders.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/cloud/browse/account_browse_runner.dart';
import 'package:hilody/src/library/data/cloud/browse/browse_track_writer.dart';
import 'package:hilody/src/library/data/cloud/listing_runner.dart';
import 'package:hilody/src/library/data/cloud/cloud_cover_ref_import.dart';
import 'package:hilody/src/library/data/cloud/cloud_row_builder.dart';
import 'package:hilody/src/library/data/cloud/cloud_song_refresh.dart';
import 'package:hilody/src/library/data/cloud/cloud_sidecar_cover_import.dart';
import 'package:hilody/src/library/data/edits/track_edits_store.dart';
import 'package:hilody/src/library/data/scan/library_passes.dart'
    as library_passes;
import 'package:hilody/src/library/data/scan/native_cover_import.dart';
import 'package:hilody/src/library/domain/cloud/remote_revision.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/tags/extra_tags.dart';
import 'package:hilody/src/library/domain/tags/track_edits.dart';
import 'package:hilody/src/library/state/cloud/browse/browse_track_writer_provider.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart'
    show SourceError, SourceErrorKind, StorageProvider, cloudStorageProvider;
import 'package:hilody/src/library/state/scan/album_grouping_settings.dart';
import 'package:hilody/src/library/state/scan/read_rules_settings.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody_subsonic/testing.dart';
import 'package:hilody_webdav/testing.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:logging/logging.dart';
import 'package:hilody_webdav/testing.dart' as dav_server;

import '../../../database/support/test_db.dart';
import '../../../support/test_app_paths.dart';
import '../fixture.dart';

import '../../../support/test_cloud_connections.dart';

final class _ManualZoneTimer implements Timer {
  _ManualZoneTimer(this.duration, this._callback);

  final Duration duration;
  final void Function() _callback;
  bool _active = true;
  int _tick = 0;

  @override
  bool get isActive => _active;

  @override
  int get tick => _tick;

  @override
  void cancel() {
    _active = false;
  }

  void fire() {
    if (!_active) return;
    _active = false;
    _tick++;
    _callback();
  }
}

class _FakeCoverImporter implements CoverImporter {
  _FakeCoverImporter({this.fail = false, this.gate});

  final bool fail;
  final Completer<void>? gate;
  int started = 0;
  int completed = 0;
  int failedAttempts = 0;
  final importedKeys = <String>[];
  final receivedBytes = <List<int>>[];
  final failureObserved = Completer<void>();

  @override
  Future<CoverImportResult> import({
    required String path,
    required String outDir,
    Object? crop,
  }) async {
    started++;
    receivedBytes.add(await File(path).readAsBytes());
    if (gate != null) {
      await gate!.future;
    }
    if (fail) {
      failedAttempts++;
      if (!failureObserved.isCompleted) failureObserved.complete();
      throw const FileSystemException('import failed');
    }
    completed++;
    final key = 'cov-key-$completed';
    importedKeys.add(key);
    return CoverImportResult.done(key: key);
  }
}

class _CountingCoverImport extends CloudCoverRefImport {
  _CountingCoverImport(
    super.db,
    super.outDir, {
    super.importer,
    this.throwOnRef,
    this.throwError,
    this.gates,
  });

  final String? throwOnRef;
  final Object? throwError;
  final Map<String, Completer<void>>? gates;
  final dispatchedRefs = <String>[];
  final loads = <Future<void>>[];
  final _waiters = <({int count, Completer<void> completer})>[];
  int inFlight = 0;
  int maxInFlight = 0;

  Future<void> waitForDispatches(int count) {
    if (dispatchedRefs.length >= count) return Future.value();
    final c = Completer<void>();
    _waiters.add((count: count, completer: c));
    return c.future;
  }

  @override
  Future<void> load(
    int sourceId,
    String ref,
    StorageProvider provider,
    CancelToken cancel,
  ) {
    dispatchedRefs.add(ref);
    for (final w in _waiters.toList()) {
      if (dispatchedRefs.length >= w.count && !w.completer.isCompleted) {
        w.completer.complete();
        _waiters.remove(w);
      }
    }
    if (ref == throwOnRef) {
      throw throwError ?? const SourceError(SourceErrorKind.unreachable);
    }
    final gate = gates?[ref];
    final f = gate != null
        ? () async {
            inFlight++;
            if (inFlight > maxInFlight) maxInFlight = inFlight;
            try {
              await gate.future;
            } finally {
              inFlight--;
            }
          }()
        : super.load(sourceId, ref, provider, cancel);
    loads.add(f);
    return f;
  }
}

final class _ConcurrentHiddenInjector extends QueryInterceptor {
  _ConcurrentHiddenInjector({
    required this.sourceId,
    required this.targetLocator,
  });

  final int sourceId;
  final String targetLocator;
  bool injected = false;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    final rows = await super.runSelect(executor, statement, args);
    if (!injected && rows.isEmpty && args.contains(targetLocator)) {
      injected = true;
      await executor.runInsert(
        'INSERT INTO tracks (uid, source_id, locator, rel_path, title, status, '
        'missing_since, added_at, updated_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          'concurrent-$targetLocator',
          sourceId,
          targetLocator,
          targetLocator,
          'Concurrent Hidden',
          TrackStatus.hidden,
          999,
          1000,
          1000,
        ],
      );
    }
    return rows;
  }
}

CloudSongItem _subsonicItem(
  String uid,
  String locator, {
  String title = 'Song',
  String? album = 'Album',
  List<String> artists = const ['Artist'],
  List<String> albumArtists = const ['Album Artist'],
  List<String> genres = const ['Rock'],
  List<String> composers = const ['Composer'],
  String? coverRef,
  String? revision = 'rev-1',
  int? sizeBytes = 4096,
}) => CloudSongItem(
  accountUid: uid,
  locator: locator,
  relPath: '',
  revision: revision,
  sizeBytes: sizeBytes,
  serverTags: CloudSongTags(
    title: title,
    coverRef: coverRef,
    album: album,
    artists: artists,
    albumArtists: albumArtists,
    genres: genres,
    composers: composers,
    trackNo: 3,
    discNo: 1,
    year: 2024,
    durationMs: 185000,
    bitrate: 320,
    codec: 'flac',
  ),
);

CloudSongItem _webDavItem(
  String uid,
  String path, {
  String? revision = '["fid",1024,"etag-1",1000]',
  int? sizeBytes = 1024,
}) => CloudSongItem(
  accountUid: uid,
  locator: path,
  relPath: path,
  revision: revision,
  sizeBytes: sizeBytes,
);

void main() {
  late AppDatabase db;
  late BrowseTrackWriter writer;
  late int clock;
  late int subsonicSourceId;
  late int webDavSourceId;
  const subsonicUid = 'subsonic-acc';
  const webDavUid = 'webdav-acc';

  Future<Track> trackById(int id) =>
      (db.select(db.tracks)..where((t) => t.id.equals(id))).getSingle();

  Future<List<Track>> allTracks() => db.select(db.tracks).get();

  Future<void> installUpdateCounter([AppDatabase? target]) async {
    final targetDb = target ?? db;
    await targetDb.customStatement(
      'CREATE TEMP TABLE track_updates (id INTEGER)',
    );
    await targetDb.customStatement(
      'CREATE TEMP TRIGGER count_track_updates AFTER UPDATE ON tracks '
      'BEGIN INSERT INTO track_updates VALUES (NEW.id); END',
    );
  }

  Future<int> updateCount([AppDatabase? target]) async =>
      (await (target ?? db)
              .customSelect('SELECT count(*) AS n FROM track_updates')
              .getSingle())
          .read<int>('n');

  setUp(() async {
    db = openTestDb();
    addTearDown(db.close);
    clock = 5000;
    subsonicSourceId = await addSource(
      db,
      kind: SourceKind.subsonic,
      uid: subsonicUid,
      name: 'Navidrome',
    );
    await addMount(db, subsonicSourceId, root: 'https://sub.example');
    webDavSourceId = await addSource(
      db,
      kind: SourceKind.webdav,
      uid: webDavUid,
      name: 'WebDAV',
    );
    await addMount(db, webDavSourceId, root: 'https://dav.example/root');
    writer = BrowseTrackWriter(db, traitsOf: testTraitsOf, now: () => clock);
  });

  group('traits decide the path', () {
    CloudSongItem opened(String path) => cloudSongForBrowsedFile(
      BrowsedFile(
        item: CloudSongItem(
          accountUid: webDavUid,
          locator: path,
          relPath: path,
        ),
        title: 'Shown title',
      ),
    );

    test(
      'a file opened from a folder page is named by its file name',
      () async {
        await writer.addToLibrary(webDavUid, [opened('Loose/Stem.mp3')]);
        final row = (await allTracks()).single;
        expect(row.tagsVersion, 0);
        expect(row.title, 'Stem');
      },
    );

    test('an unread file is stored under what its listing says, its tags still '
        'to be read', () async {
      const listed = CloudSongItem(
        accountUid: webDavUid,
        locator: 'Loose/listed.mp3',
        relPath: 'Loose/listed.mp3',
        listedTitle: 'Listed Title',
        listedArtist: 'Listed Artist',
        listedDuration: Duration(seconds: 61),
        listedCover: true,
      );
      // As the menu and the heart of a row hand it on.
      final song = cloudSongForBrowsedFile(
        const BrowsedFile(
          item: listed,
          title: 'Listed Title',
          artist: 'Listed Artist',
          durationMs: 61000,
        ),
      );
      expect(song.listedCover, isTrue);
      await writer.ensureTrack(webDavUid, [song]);
      final row = (await allTracks()).single;
      expect(
        (row.title, row.artist, row.durationMs, row.tagsVersion, row.album),
        ('Listed Title', 'Listed Artist', 61000, 0, null),
      );
    });

    test('a length a broken read gave a song outside the Library takes the '
        'listed one', () async {
      Future<void> row(String name, {required int inLibrary}) =>
          db.customStatement(
            'INSERT INTO tracks (uid, source_id, locator, rel_path, title, '
            'status, in_library, tags_version, duration_ms, bitrate, added_at, '
            "updated_at) VALUES (?, ?, ?, ?, 'T', 'remote', ?, 5, 1000, 9000, "
            '1, 1)',
            [name, webDavSourceId, '$name.mp3', '$name.mp3', inLibrary],
          );
      await row('out', inLibrary: 0);
      await row('unlisted', inLibrary: 0);
      await row('in', inLibrary: 1);

      await writer.ensureTrack(webDavUid, [
        for (final name in ['out', 'unlisted', 'in'])
          CloudSongItem(
            accountUid: webDavUid,
            locator: '$name.mp3',
            relPath: '$name.mp3',
            listedDuration: name == 'unlisted'
                ? null
                : const Duration(seconds: 200),
          ),
      ]);

      // Version 4: read again once saved. No length: the player stores its own.
      expect(
        {
          for (final t in await allTracks())
            t.locator: (t.durationMs, t.bitrate, t.tagsVersion),
        },
        {
          'out.mp3': (200000, null, 4),
          'unlisted.mp3': (null, null, 4),
          'in.mp3': (1000, 9000, 5),
        },
      );
    });

    test(
      'an artist the user blanked is not filled in from the listing',
      () async {
        await upsertTrackEdit(
          db,
          trackUid: trackUid(webDavUid, 'Loose/blank.mp3'),
          edits: TrackEdits({TrackEditField.artist: null}),
          sourceKind: TrackEditSourceKind.file,
          now: 1,
        );
        await writer.ensureTrack(webDavUid, [
          const CloudSongItem(
            accountUid: webDavUid,
            locator: 'Loose/blank.mp3',
            relPath: 'Loose/blank.mp3',
            listedTitle: 'Listed Title',
            listedArtist: 'Listed Artist',
          ),
        ]);
        final row = (await allTracks()).single;
        expect((row.title, row.artist), ('Listed Title', null));
      },
    );

    test('that file keeps the stored sidecars of its row', () async {
      await writer.ensureTrack(webDavUid, [
        const CloudSongItem(
          accountUid: webDavUid,
          locator: 'Loose/a.mp3',
          relPath: 'Loose/a.mp3',
          lrcLocator: 'Loose/a.lrc',
          coverLocator: 'Loose/cover.jpg',
          sidecarsListed: true,
        ),
      ]);
      await writer.addToLibrary(webDavUid, [opened('Loose/a.mp3')]);
      final details = await db.select(db.trackDetails).getSingle();
      expect(details.lrcLocator, 'Loose/a.lrc');
      expect(details.coverSrc, 'Loose/cover.jpg');
    });

    test(
      'a source that cannot refresh songs never relinks a lost one',
      () async {
        final inert = BrowseTrackWriter(
          db,
          traitsOf: (_) => const CloudSourceTraits(
            browseView: CloudBrowseView.library,
            savesCollections: false,
            scansIntoLibrary: false,
            hasFileNames: false,
            refreshesSongs: false,
            loginInKeyring: false,
            songsDirectlyInFolder: false,
          ),
          now: () => clock,
        );
        await inert.addToLibrary(subsonicUid, [
          _subsonicItem(subsonicUid, 'old'),
        ]);
        await db.customStatement("UPDATE tracks SET scan_error = 'cloud_gone'");
        await inert.addToLibrary(subsonicUid, [
          _subsonicItem(subsonicUid, 'new'),
        ]);
        expect(
          {for (final t in await allTracks()) t.locator: t.scanError},
          {'old': 'cloud_gone', 'new': null},
        );
      },
    );
  });

  group('Subsonic ensureTrack and addToLibrary', () {
    test('creates remote track without touching in_library', () async {
      final item = _subsonicItem(
        subsonicUid,
        's-1',
        title: 'Midnight',
        coverRef: 'al-1',
        revision: 'fp-1',
      );
      final ids = await writer.ensureTrack(subsonicUid, [item]);
      expect(ids, hasLength(1));

      final t = await trackById(ids.single.value);
      expect(t.status, TrackStatus.remote);
      expect(t.inLibrary, 0);
      expect(t.lib, 0);
      expect(t.relPath, '');
      expect(t.revision, 'fp-1');
      expect(t.sizeBytes, 4096);
      expect(t.title, 'Midnight');
      expect(t.artist, 'Artist');
      expect(t.album, 'Album');
      expect(t.albumArtist, 'Album Artist');
      expect(t.genre, 'Rock');
      expect(t.composer, 'Composer');
      expect(t.trackNo, 3);
      expect(t.discNo, 1);
      expect(t.year, 2024);
      expect(t.durationMs, 185000);
      expect(t.bitrate, 320);
      expect(t.codec, 'flac');

      final details = await (db.select(
        db.trackDetails,
      )..where((d) => d.trackId.equals(t.id))).getSingle();
      expect(details.coverSrc, 'al-1');

      expect(
        (await db.select(db.trackArtists).get()).single.artistName,
        'Artist',
      );
      expect(
        (await db.select(db.trackAlbumArtists).get()).single.artistName,
        'Album Artist',
      );
      expect((await db.select(db.trackGenres).get()).single.genreName, 'Rock');
      expect(
        (await db.select(db.trackComposers).get()).single.composerName,
        'Composer',
      );
    });

    test('ensureTrack ignores caller mutations to item list and tag lists after call', () async {
      final artists = ['Orig Artist'];
      final albumArtists = ['Orig Album Artist'];
      final genres = ['Orig Genre'];
      final composers = ['Orig Composer'];
      final items = [
        _subsonicItem(
          subsonicUid,
          'orig-1',
          title: 'Original',
          artists: artists,
          albumArtists: albumArtists,
          genres: genres,
          composers: composers,
          coverRef: 'orig-cov',
        ),
      ];

      final future = writer.ensureTrack(subsonicUid, items);
      // Mutate every caller-owned list synchronously before awaiting.
      items[0] = _subsonicItem(
        'other-account',
        'tampered-1',
        title: 'Tampered',
        coverRef: 'tampered-cov',
      );
      items.add(_subsonicItem(subsonicUid, 'appended-1', title: 'Appended'));
      artists[0] = 'Mutated Artist';
      artists.add('Extra Artist');
      albumArtists[0] = 'Mutated Album Artist';
      genres[0] = 'Mutated Genre';
      composers[0] = 'Mutated Composer';

      final ids = await future;
      expect(ids, hasLength(1));

      final rows = await allTracks();
      expect(rows, hasLength(1));
      final t = rows.single;
      expect(t.id, ids.single.value);
      expect(t.locator, 'orig-1');
      expect(t.title, 'Original');
      expect(t.artist, 'Orig Artist');
      expect(t.albumArtist, 'Orig Album Artist');
      expect(t.genre, 'Orig Genre');
      expect(t.composer, 'Orig Composer');
      expect(
        (await db.select(db.trackArtists).get()).map((r) => r.artistName),
        ['Orig Artist'],
      );
      expect(
        (await db.select(db.trackAlbumArtists).get()).map((r) => r.artistName),
        ['Orig Album Artist'],
      );
      expect((await db.select(db.trackGenres).get()).map((r) => r.genreName), [
        'Orig Genre',
      ]);
      expect(
        (await db.select(db.trackComposers).get()).map((r) => r.composerName),
        ['Orig Composer'],
      );
      final details = await db.select(db.trackDetails).get();
      expect(details.single.coverSrc, 'orig-cov');
    });

    test('addToLibrary snapshots items and tags synchronously and keeps the batch cap', () async {
      final server = Server(addTearDown);
      await server.start((r) {
        if (r.uri.path.endsWith('getCoverArt.view')) {
          r.response
            ..headers.set('content-type', 'image/png')
            ..add([137, 80, 78, 71]);
        } else {
          respond(r, data: {});
        }
      });
      final importer = _FakeCoverImporter();
      final covers = _CountingCoverImport(db, 'unused', importer: importer);
      final coverWriter = BrowseTrackWriter(
        db,
        traitsOf: testTraitsOf,
        covers: covers,
        providerFor: (uid) => uid == subsonicUid ? server.provider : null,
        now: () => clock,
      );

      final artists = ['Snap Artist'];
      final items = [
        _subsonicItem(
          subsonicUid,
          'snap-1',
          title: 'Snap Song',
          artists: artists,
          coverRef: 'snap-cov',
        ),
      ];

      final future = coverWriter.addToLibrary(subsonicUid, items);
      items[0] = _subsonicItem(
        'other-account',
        'evil-1',
        title: 'Evil',
        coverRef: 'evil-cov',
      );
      items.add(_subsonicItem(subsonicUid, 'extra-1', coverRef: 'extra-cov'));
      artists[0] = 'Mutated Artist';

      final result = await future;
      expect(result, (added: 1, already: 0, notRemote: 0));
      await covers.waitForDispatches(1);
      await Future.wait(covers.loads);

      expect(covers.dispatchedRefs, ['snap-cov']);
      final rows = await allTracks();
      expect(rows, hasLength(1));
      expect(rows.single.locator, 'snap-1');
      expect(rows.single.artist, 'Snap Artist');
      expect(rows.single.inLibrary, 1);

      // Starting with 1001 items and shrinking immediately still trips the cap.
      final over = [
        for (var i = 0; i < 1001; i++) _subsonicItem(subsonicUid, 'over-$i'),
      ];
      final overFuture = writer.addToLibrary(subsonicUid, over);
      over.removeLast();
      await expectLater(overFuture, throwsArgumentError);

      // Starting with 1000 items and appending immediately still writes only 1000.
      final exact = [
        for (var i = 0; i < 1000; i++) _subsonicItem(subsonicUid, 'cap-$i'),
      ];
      final exactFuture = writer.addToLibrary(subsonicUid, exact);
      exact.add(_subsonicItem(subsonicUid, 'cap-1000'));
      expect(await exactFuture, (added: 1000, already: 0, notRemote: 0));
      expect(await allTracks(), hasLength(1001));
    });

    test('compact browse JSON missing a required key stores null revision, then refreshes once then zero', () async {
      final albumJson = jsonDecode(
        File('test/fixtures/subsonic/navidrome/getAlbum.json')
            .readAsStringSync(),
      ) as Map<String, dynamic>;
      final albumObj =
          (albumJson['subsonic-response'] as Map<String, dynamic>)['album']
              as Map<String, dynamic>;
      albumObj['id'] ??= 'al-1';
      albumObj['name'] ??= 'Divide 0';
      final compactSong =
          (albumObj['song'] as List).first as Map<String, dynamic>;
      compactSong.remove('replayGain');

      final songJson = jsonDecode(
        File('test/fixtures/subsonic/navidrome/getSong.json')
            .readAsStringSync(),
      ) as Map<String, dynamic>;
      final detailSong =
          (songJson['subsonic-response'] as Map<String, dynamic>)['song']
              as Map<String, dynamic>;
      final expectedDetailRevision = SubsonicSong.fromJson(
        detailSong,
        detail: true,
      ).revision;
      expect(expectedDetailRevision, isNotNull);

      final server = Server(addTearDown);
      await server.start((r) {
        if (r.uri.path.endsWith('getAlbum.view')) {
          r.response
            ..headers.contentType = ContentType.json
            ..write(jsonEncode(albumJson));
        } else if (r.uri.path.endsWith('getSong.view')) {
          r.response
            ..headers.contentType = ContentType.json
            ..write(jsonEncode(songJson));
        } else {
          respond(r, data: {});
        }
      });

      final browse = SubsonicLibraryBrowse(
        SubsonicProvider(server.client),
        accountUid: subsonicUid,
      );
      final detail = (await browse.album(
        'al-1',
        cancel: CancelToken(),
      ) as Ok<CloudAlbumDetail, Object>).value;
      final browsedSong = detail.songs.single;
      expect(browsedSong.revision, isNull);

      final ids = await writer.ensureTrack(subsonicUid, [browsedSong]);
      expect((await trackById(ids.single.value)).revision, isNull);

      await installUpdateCounter();
      final refresh = CloudSongRefresh(
        db,
        traitsOf: testTraitsOf,
        providerFor: (uid) => uid == subsonicUid ? server.provider : null,
        reportAuthFailed: (_) async {},
        covers: CloudCoverRefImport(
          db,
          'unused',
          importer: _FakeCoverImporter(),
        ),
      );

      await refresh.refresh(ids.single.value);
      expect(
        server.requests.where((r) => r.uri.path.endsWith('getSong.view')),
        hasLength(1),
      );
      expect(await updateCount(), 1);
      expect(
        (await trackById(ids.single.value)).revision,
        expectedDetailRevision,
      );

      await refresh.refresh(ids.single.value);
      expect(
        server.requests.where((r) => r.uri.path.endsWith('getSong.view')),
        hasLength(2),
      );
      expect(await updateCount(), 1);
    });

    test(
      'ensureTrack twice returns same ids with 0 new rows and 0 updates',
      () async {
        final items = [
          _subsonicItem(subsonicUid, 's-1', title: 'One'),
          _subsonicItem(subsonicUid, 's-2', title: 'Two'),
          _subsonicItem(subsonicUid, 's-1', title: 'One Again'),
        ];
        final first = await writer.ensureTrack(subsonicUid, items);
        expect(first, hasLength(3));
        expect(first[0], first[2]);
        expect(first[0], isNot(first[1]));
        expect(await allTracks(), hasLength(2));

        await installUpdateCounter();
        final second = await writer.ensureTrack(subsonicUid, items);
        expect(second, first);
        expect(await allTracks(), hasLength(2));
        expect(await updateCount(), 0);
      },
    );

    test(
      'addToLibrary of 20-track album adds all once and reruns as already',
      () async {
        final album = [
          for (var i = 0; i < 20; i++)
            _subsonicItem(subsonicUid, 'alb-$i', title: 'Track $i'),
        ];
        final first = await writer.addToLibrary(subsonicUid, album);
        expect(first, (added: 20, already: 0, notRemote: 0));

        final rows = await allTracks();
        expect(rows, hasLength(20));
        for (final row in rows) {
          expect(row.status, TrackStatus.remote);
          expect(row.inLibrary, 1);
          expect(row.lib, 1);
          expect(row.addedAt, 5000);
        }

        clock = 9000;
        final second = await writer.addToLibrary(subsonicUid, album);
        expect(second, (added: 0, already: 20, notRemote: 0));
        expect(await allTracks(), hasLength(20));
        for (final row in await allTracks()) {
          expect(row.addedAt, 5000);
        }
      },
    );

    test('addToLibrary enforces exact bounds 1..1000', () async {
      await expectLater(
        writer.addToLibrary(subsonicUid, const []),
        throwsArgumentError,
      );
      final tooMany = [
        for (var i = 0; i < 1001; i++) _subsonicItem(subsonicUid, 'over-$i'),
      ];
      await expectLater(
        writer.addToLibrary(subsonicUid, tooMany),
        throwsArgumentError,
      );
      expect(await allTracks(), isEmpty);

      final exact = [
        for (var i = 0; i < 1000; i++) _subsonicItem(subsonicUid, 'ok-$i'),
      ];
      expect(await writer.addToLibrary(subsonicUid, exact), (
        added: 1000,
        already: 0,
        notRemote: 0,
      ));
      expect(await allTracks(), hasLength(1000));
    });

    test('failure mid-transaction rolls back promotion, inserts and starts no artwork in addToLibrary', () async {
      final seededId = await addAgedTrack(
        db,
        subsonicSourceId,
        'seeded-hidden',
        TrackStatus.hidden,
        at: 1000,
        rating: 42,
      );
      await db.customStatement(
        'CREATE TEMP TRIGGER abort_membership BEFORE UPDATE OF in_library ON tracks '
        "WHEN NEW.in_library = 1 BEGIN SELECT RAISE(ABORT, 'mid-tx failure'); END",
      );

      var resolverCalls = 0;
      final covers = _CountingCoverImport(
        db,
        'unused',
        importer: _FakeCoverImporter(),
      );
      final guardedWriter = BrowseTrackWriter(
        db,
        traitsOf: testTraitsOf,
        covers: covers,
        providerFor: (_) {
          resolverCalls++;
          return null;
        },
        now: () => clock,
      );

      final album = [
        _subsonicItem(
          subsonicUid,
          'seeded-hidden',
          title: 'Ignored',
          coverRef: 'cov-seeded',
        ),
        for (var i = 0; i < 5; i++)
          _subsonicItem(
            subsonicUid,
            'fail-$i',
            title: 'Song $i',
            coverRef: 'cov-$i',
          ),
      ];
      await expectLater(
        guardedWriter.addToLibrary(subsonicUid, album),
        throwsConstraint('mid-tx failure'),
      );
      await pumpEventQueue();

      final rows = await allTracks();
      expect(rows, hasLength(1));
      final original = rows.single;
      expect(original.id, seededId);
      expect(original.status, TrackStatus.hidden);
      expect(original.rating, 42);
      expect(original.inLibrary, 0);
      expect(original.updatedAt, 1000);
      expect(await db.select(db.trackArtists).get(), isEmpty);
      expect(await db.select(db.trackDetails).get(), isEmpty);
      expect(resolverCalls, 0);
      expect(covers.dispatchedRefs, isEmpty);
    });

    test('child-name insert failure after promotion and details rolls back ensureTrack completely', () async {
      final seededId = await addAgedTrack(
        db,
        subsonicSourceId,
        'seed-missing',
        TrackStatus.missing,
        at: 1000,
        rating: 65,
      );
      await db.customStatement(
        'CREATE TEMP TRIGGER abort_child_name BEFORE INSERT ON track_artists '
        "WHEN NEW.artist_name = 'Abort Artist' BEGIN SELECT RAISE(ABORT, 'child name insert failed'); END",
      );

      var resolverCalls = 0;
      final covers = _CountingCoverImport(
        db,
        'unused',
        importer: _FakeCoverImporter(),
      );
      final guardedWriter = BrowseTrackWriter(
        db,
        traitsOf: testTraitsOf,
        covers: covers,
        providerFor: (_) {
          resolverCalls++;
          return null;
        },
        now: () => clock,
      );

      await expectLater(
        guardedWriter.ensureTrack(subsonicUid, [
          _subsonicItem(subsonicUid, 'seed-missing', coverRef: 'cov-seed'),
          _subsonicItem(
            subsonicUid,
            'new-1',
            coverRef: 'cov-1',
            artists: const ['Abort Artist'],
          ),
        ]),
        throwsConstraint('child name insert failed'),
      );
      await pumpEventQueue();

      final rows = await allTracks();
      expect(rows, hasLength(1));
      final original = rows.single;
      expect(original.id, seededId);
      expect(original.status, TrackStatus.missing);
      expect(original.missingSince, 1000);
      expect(original.rating, 65);
      expect(original.updatedAt, 1000);
      expect(await db.select(db.trackArtists).get(), isEmpty);
      expect(await db.select(db.trackDetails).get(), isEmpty);
      expect(resolverCalls, 0);
      expect(covers.dispatchedRefs, isEmpty);
    });

    test(
      'clears cloud_gone on existing row without altering tags or user columns',
      () async {
        final id = await addTrack(
          db,
          subsonicSourceId,
          locator: 'gone-1',
          title: 'Stored Title',
          status: TrackStatus.remote,
          rating: 85,
          now: 1000,
        );
        await db.customStatement(
          "UPDATE tracks SET scan_error = 'cloud_gone', in_library = 1 WHERE id = ?",
          [id],
        );

        final ids = await writer.ensureTrack(subsonicUid, [
          _subsonicItem(subsonicUid, 'gone-1', title: 'Different Browse Title'),
        ]);
        expect(ids, [TrackId(id)]);

        final t = await trackById(id);
        expect(t.scanError, isNull);
        expect(t.title, 'Stored Title');
        expect(t.rating, 85);
        expect(t.inLibrary, 1);
        expect(t.status, TrackStatus.remote);
      },
    );

    test(
      'does not clear unrelated scan_error or overwrite existing tags',
      () async {
        final ids = await writer.ensureTrack(subsonicUid, [
          _subsonicItem(
            subsonicUid,
            'keep-1',
            title: 'Original Title',
            artists: const ['Original Artist'],
          ),
        ]);
        final id = ids.single.value;
        await db.customStatement(
          "UPDATE tracks SET scan_error = 'corrupt', rating = 77, lyrics_offset_ms = 250 WHERE id = ?",
          [id],
        );

        final second = await writer.ensureTrack(subsonicUid, [
          _subsonicItem(
            subsonicUid,
            'keep-1',
            title: 'Overwritten Title',
            artists: const ['New Artist'],
            album: 'New Album',
          ),
        ]);
        expect(second, [TrackId(id)]);

        final t = await trackById(id);
        expect(t.title, 'Original Title');
        expect(t.artist, 'Original Artist');
        expect(t.album, 'Album');
        expect(t.scanError, 'corrupt');
        expect(t.rating, 77);
        expect(t.lyricsOffsetMs, 250);
        expect(
          (await db.select(db.trackArtists).get()).single.artistName,
          'Original Artist',
        );
      },
    );

    test('addToLibrary dispatches distinct cover refs asynchronously after returning', () async {
      final server = Server(addTearDown);
      await server.start((r) {
        if (r.uri.path.endsWith('getCoverArt.view')) {
          r.response
            ..headers.set('content-type', 'image/png')
            ..add([137, 80, 78, 71]);
        } else {
          respond(r, data: {});
        }
      });
      final gate = Completer<void>();
      final importer = _FakeCoverImporter(gate: gate);
      final covers = _CountingCoverImport(db, 'unused', importer: importer);
      var resolverCalls = 0;
      final coverWriter = BrowseTrackWriter(
        db,
        traitsOf: testTraitsOf,
        covers: covers,
        providerFor: (uid) {
          resolverCalls++;
          return uid == subsonicUid ? server.provider : null;
        },
        now: () => clock,
      );

      final result = await coverWriter.addToLibrary(subsonicUid, [
        _subsonicItem(subsonicUid, 'c-1', coverRef: 'art-A'),
        _subsonicItem(subsonicUid, 'c-2', coverRef: 'art-A'),
        _subsonicItem(subsonicUid, 'c-3', coverRef: 'art-B'),
        _subsonicItem(subsonicUid, 'c-4', coverRef: null),
        _subsonicItem(subsonicUid, 'c-5', coverRef: '   '),
      ]);
      expect(result, (added: 5, already: 0, notRemote: 0));
      expect(importer.completed, 0);

      await covers.waitForDispatches(2);
      expect(importer.completed, 0);
      expect(resolverCalls, 1);
      expect(covers.dispatchedRefs, ['art-A', 'art-B']);

      gate.complete();
      await Future.wait(covers.loads);

      final requestedIds = server.params
          .where((p) => p.containsKey('id'))
          .map((p) => p['id'])
          .toList();
      expect(requestedIds, hasLength(2));
      expect(requestedIds, unorderedEquals(['art-A', 'art-B']));

      final rows = {for (final r in await allTracks()) r.locator: r};
      expect(rows['c-1']!.coverKey, isNotNull);
      expect(rows['c-2']!.coverKey, rows['c-1']!.coverKey);
      expect(rows['c-3']!.coverKey, isNotNull);
      expect(rows['c-3']!.coverKey, isNot(rows['c-1']!.coverKey));
      expect(rows['c-4']!.coverKey, isNull);
      expect(rows['c-5']!.coverKey, isNull);
    });

    test(
      'addToLibrary skips client resolution when no cover refs or no importer',
      () async {
        var resolverCalls = 0;
        final covers = _CountingCoverImport(
          db,
          'unused',
          importer: _FakeCoverImporter(),
        );
        final withCovers = BrowseTrackWriter(
          db,
          traitsOf: testTraitsOf,
          covers: covers,
          providerFor: (_) {
            resolverCalls++;
            return null;
          },
          now: () => clock,
        );
        expect(
          await withCovers.addToLibrary(subsonicUid, [
            _subsonicItem(subsonicUid, 'no-cov-1', coverRef: null),
            _subsonicItem(subsonicUid, 'no-cov-2', coverRef: '   '),
          ]),
          (added: 2, already: 0, notRemote: 0),
        );

        final withoutImporter = BrowseTrackWriter(
          db,
          traitsOf: testTraitsOf,
          covers: null,
          providerFor: (_) {
            resolverCalls++;
            return null;
          },
          now: () => clock,
        );
        expect(
          await withoutImporter.addToLibrary(subsonicUid, [
            _subsonicItem(subsonicUid, 'has-cov-1', coverRef: 'art-1'),
          ]),
          (added: 1, already: 0, notRemote: 0),
        );

        await pumpEventQueue();
        expect(resolverCalls, 0);
        expect(covers.dispatchedRefs, isEmpty);
      },
    );

    test('addToLibrary succeeds and persists membership when client resolver throws', () async {
      final covers = _CountingCoverImport(
        db,
        'unused',
        importer: _FakeCoverImporter(),
      );
      final syncAttempted = Completer<void>();
      final syncThrowWriter = BrowseTrackWriter(
        db,
        traitsOf: testTraitsOf,
        covers: covers,
        providerFor: (_) {
          if (!syncAttempted.isCompleted) syncAttempted.complete();
          throw const SourceError(SourceErrorKind.unreachable);
        },
        now: () => clock,
      );
      expect(
        await syncThrowWriter.addToLibrary(subsonicUid, [
          _subsonicItem(subsonicUid, 'throw-sync', coverRef: 'art-sync'),
        ]),
        (added: 1, already: 0, notRemote: 0),
      );
      await syncAttempted.future;

      final asyncAttempted = Completer<void>();
      final asyncThrowWriter = BrowseTrackWriter(
        db,
        traitsOf: testTraitsOf,
        covers: covers,
        providerFor: (_) async {
          if (!asyncAttempted.isCompleted) asyncAttempted.complete();
          throw const SourceError(SourceErrorKind.unreachable);
        },
        now: () => clock,
      );
      expect(
        await asyncThrowWriter.addToLibrary(subsonicUid, [
          _subsonicItem(subsonicUid, 'throw-async', coverRef: 'art-async'),
        ]),
        (added: 1, already: 0, notRemote: 0),
      );
      await asyncAttempted.future;
      await pumpEventQueue();

      final rows = {for (final r in await allTracks()) r.locator: r};
      expect(rows['throw-sync']!.inLibrary, 1);
      expect(rows['throw-sync']!.lib, 1);
      expect(rows['throw-async']!.inLibrary, 1);
      expect(rows['throw-async']!.lib, 1);
      expect(covers.dispatchedRefs, isEmpty);
    });

    test(
      'addToLibrary imports covers once async client resolver completes later',
      () async {
        final server = Server(addTearDown);
        await server.start((r) {
          if (r.uri.path.endsWith('getCoverArt.view')) {
            r.response
              ..headers.set('content-type', 'image/png')
              ..add([137, 80, 78, 71]);
          } else {
            respond(r, data: {});
          }
        });
        final importer = _FakeCoverImporter();
        final covers = _CountingCoverImport(db, 'unused', importer: importer);
        final clientReady = Completer<StorageProvider?>();
        var resolverCalls = 0;
        final coverWriter = BrowseTrackWriter(
          db,
          traitsOf: testTraitsOf,
          covers: covers,
          providerFor: (uid) {
            resolverCalls++;
            return clientReady.future;
          },
          now: () => clock,
        );

        final result = await coverWriter.addToLibrary(subsonicUid, [
          _subsonicItem(subsonicUid, 'late-1', coverRef: 'art-L1'),
          _subsonicItem(subsonicUid, 'late-2', coverRef: 'art-L2'),
        ]);
        expect(result, (added: 2, already: 0, notRemote: 0));
        expect(covers.dispatchedRefs, isEmpty);

        clientReady.complete(server.provider);
        await covers.waitForDispatches(2);
        await Future.wait(covers.loads);

        expect(resolverCalls, 1);
        expect(covers.dispatchedRefs, ['art-L1', 'art-L2']);
        final rows = {for (final r in await allTracks()) r.locator: r};
        expect(rows['late-1']!.coverKey, isNotNull);
        expect(rows['late-2']!.coverKey, isNotNull);
      },
    );

    test('addToLibrary observes real-byte cover import failure and isolates per-ref load errors', () async {
      final server = Server(addTearDown);
      await server.start((r) {
        if (r.uri.path.endsWith('getCoverArt.view')) {
          r.response
            ..headers.set('content-type', 'image/png')
            ..add([137, 80, 78, 71]);
        } else {
          respond(r, data: {});
        }
      });
      final failingImporter = _FakeCoverImporter(fail: true);
      final failingCovers = _CountingCoverImport(
        db,
        'unused',
        importer: failingImporter,
      );
      final coverWriter = BrowseTrackWriter(
        db,
        traitsOf: testTraitsOf,
        covers: failingCovers,
        providerFor: (uid) => uid == subsonicUid ? server.provider : null,
        now: () => clock,
      );

      final result = await coverWriter.addToLibrary(subsonicUid, [
        _subsonicItem(subsonicUid, 'err-1', coverRef: 'art-fail'),
      ]);
      expect(result, (added: 1, already: 0, notRemote: 0));

      await failingImporter.failureObserved.future;
      await Future.wait(failingCovers.loads);
      expect(failingCovers.dispatchedRefs, ['art-fail']);
      expect(failingImporter.failedAttempts, 1);
      expect(failingImporter.receivedBytes.single, [137, 80, 78, 71]);
      final failedRow = (await allTracks()).single;
      expect(failedRow.inLibrary, 1);
      expect(failedRow.coverKey, isNull);

      // Synchronous throw from one load does not prevent the other ref from importing.
      final okImporter = _FakeCoverImporter();
      final isolatedCovers = _CountingCoverImport(
        db,
        'unused',
        importer: okImporter,
        throwOnRef: 'art-throw',
      );
      final isolatedWriter = BrowseTrackWriter(
        db,
        traitsOf: testTraitsOf,
        covers: isolatedCovers,
        providerFor: (uid) => uid == subsonicUid ? server.provider : null,
        now: () => clock,
      );
      expect(
        await isolatedWriter.addToLibrary(subsonicUid, [
          _subsonicItem(subsonicUid, 'iso-1', coverRef: 'art-throw'),
          _subsonicItem(subsonicUid, 'iso-2', coverRef: 'art-ok'),
        ]),
        (added: 2, already: 0, notRemote: 0),
      );
      await isolatedCovers.waitForDispatches(2);
      await Future.wait(isolatedCovers.loads);
      expect(isolatedCovers.dispatchedRefs, ['art-throw', 'art-ok']);
      final rows = {for (final r in await allTracks()) r.locator: r};
      expect(rows['iso-1']!.coverKey, isNull);
      expect(rows['iso-2']!.coverKey, isNotNull);
    });

    test('failed background cover HTTP request does not log credentials or query URL', () async {
      final server = Server(addTearDown);
      await server.start((r) {
        r.response.statusCode = 500;
      });
      final previousLevel = Logger.root.level;
      Logger.root.level = Level.ALL;
      final logs = <LogRecord>[];
      final logSub = Logger.root.onRecord.listen(logs.add);
      addTearDown(() async {
        await logSub.cancel();
        Logger.root.level = previousLevel;
      });

      final covers = _CountingCoverImport(
        db,
        'unused',
        importer: _FakeCoverImporter(),
      );
      final coverWriter = BrowseTrackWriter(
        db,
        traitsOf: testTraitsOf,
        covers: covers,
        providerFor: (uid) => uid == subsonicUid ? server.provider : null,
        now: () => clock,
      );

      expect(
        await coverWriter.addToLibrary(subsonicUid, [
          _subsonicItem(subsonicUid, 'http-err', coverRef: 'art-500'),
        ]),
        (added: 1, already: 0, notRemote: 0),
      );
      await covers.waitForDispatches(1);
      await Future.wait(covers.loads);

      expect(
        server.requests.where((r) => r.uri.path.endsWith('getCoverArt.view')),
        hasLength(1),
      );
      for (final record in logs) {
        final text = '${record.message} ${record.error} ${record.stackTrace}';
        for (final forbidden in const [
          'päss',
          'A+B',
          'A%2BB',
          't=',
          's=',
          'server-secret',
          'getCoverArt.view?',
        ]) {
          expect(text, isNot(contains(forbidden)));
        }
      }
    });

    test('browseTrackWriterProvider resolves client after storage provider disposes and swallows restore errors', () async {
      final coverRequested = Completer<void>();
      final server = Server(addTearDown);
      await server.start((r) {
        if (r.uri.path.endsWith('getCoverArt.view')) {
          if (!coverRequested.isCompleted) coverRequested.complete();
          r.response.statusCode = 404;
        } else {
          respond(r, data: {});
        }
      });
      final cacheDir = await Directory.systemTemp.createTemp('writer-prov-');
      addTearDown(() => cacheDir.delete(recursive: true));

      var builds = 0;
      var disposes = 0;
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          extensionRegistryProvider.overrideWithValue(
            ExtensionRegistry()..install(const [OnlineExtension()]),
          ),
          appPathsProvider.overrideWithValue(TestAppPaths.single(cacheDir)),
          currentReadRulesProvider.overrideWithValue(LibraryReadRules.defaults),
          cloudStorageProvider.overrideWith((ref, uid) async {
            builds++;
            ref.onDispose(() => disposes++);
            return SubsonicProvider(server.client);
          }),
        ],
      );
      addTearDown(container.dispose);

      await container.read(cloudStorageProvider(subsonicUid).future);
      await pumpEventQueue();
      expect(builds, 1);
      expect(disposes, 1);

      final result = await container
          .read(browseTrackWriterProvider)
          .addToLibrary(subsonicUid, [
            _subsonicItem(subsonicUid, 'prov-1', coverRef: 'art-prov'),
          ]);
      expect(result, (added: 1, already: 0, notRemote: 0));
      await coverRequested.future;
      expect(builds, 2);
      expect(
        server.params
            .where((p) => p.containsKey('id'))
            .map((p) => p['id'])
            .toList(),
        ['art-prov'],
      );

      // Failed restoration in background runs once without retry timers and
      // does not fail addToLibrary.
      final activeTimers = <Timer>[];
      await runZoned(
        () async {
          var restoreAttempts = 0;
          var storageDisposes = 0;
          final failedRestore = Completer<void>();
          final failingContainer = ProviderContainer(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              extensionRegistryProvider.overrideWithValue(
                ExtensionRegistry()..install(const [OnlineExtension()]),
              ),
              appPathsProvider.overrideWithValue(TestAppPaths.single(cacheDir)),
              currentReadRulesProvider.overrideWithValue(
                LibraryReadRules.defaults,
              ),
              cloudStorageProvider.overrideWith((ref, uid) async {
                restoreAttempts++;
                ref.onDispose(() => storageDisposes++);
                if (!failedRestore.isCompleted) failedRestore.complete();
                throw const SourceError(SourceErrorKind.authFailed);
              }),
            ],
          );
          addTearDown(failingContainer.dispose);

          expect(
            await failingContainer.read(browseTrackWriterProvider).addToLibrary(
              subsonicUid,
              [_subsonicItem(subsonicUid, 'prov-fail', coverRef: 'art-err')],
            ),
            (added: 1, already: 0, notRemote: 0),
          );
          await failedRestore.future;
          await pumpEventQueue();

          expect(restoreAttempts, 1);
          expect(storageDisposes, 1);
          expect(activeTimers.where((t) => t.isActive), isEmpty);
          final rows = {for (final r in await allTracks()) r.locator: r};
          expect(rows['prov-fail']!.inLibrary, 1);
        },
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, duration, f) {
            final timer = parent.createTimer(zone, duration, f);
            activeTimers.add(timer);
            return timer;
          },
        ),
      );
    });

    test('browseTrackWriterProvider bounds hung storage resolution, disposes storage, ignores late values, and cancels its timer on every exit', () async {
      var coverRequests = 0;
      final server = Server(addTearDown);
      await server.start((r) {
        if (r.uri.path.endsWith('getCoverArt.view')) {
          coverRequests++;
          r.response.statusCode = 404;
        } else {
          respond(r, data: {});
        }
      });
      final cacheDir = await Directory.systemTemp.createTemp('writer-hung-');
      addTearDown(() => cacheDir.delete(recursive: true));

      final capturedTimers = <_ManualZoneTimer>[];
      await runZoned(
        () async {
          var storageDisposes = 0;
          final hungGate = Completer<StorageProvider>();
          final container = ProviderContainer(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              extensionRegistryProvider.overrideWithValue(
                ExtensionRegistry()..install(const [OnlineExtension()]),
              ),
              appPathsProvider.overrideWithValue(TestAppPaths.single(cacheDir)),
              currentReadRulesProvider.overrideWithValue(
                LibraryReadRules.defaults,
              ),
              cloudStorageProvider.overrideWith((ref, uid) {
                ref.onDispose(() => storageDisposes++);
                return hungGate.future;
              }),
            ],
          );
          addTearDown(container.dispose);

          // Keep the writer provider mounted for the entire test.
          final writerSub = container.listen(
            browseTrackWriterProvider,
            (_, _) {},
          );
          addTearDown(writerSub.close);

          final added = await container
              .read(browseTrackWriterProvider)
              .addToLibrary(subsonicUid, [
                _subsonicItem(subsonicUid, 'hung-song', coverRef: 'art-hung'),
              ]);
          expect(added, (added: 1, already: 0, notRemote: 0));
          await pumpEventQueue();

          // Background lookup created one 10-second deadline timer and has
          // not disposed storage yet.
          final deadlineTimers = capturedTimers
              .where((t) => t.duration == AccountBrowseRunner.defaultTimeout)
              .toList();
          expect(deadlineTimers, hasLength(1));
          expect(deadlineTimers.single.isActive, isTrue);
          expect(storageDisposes, 0);

          // Firing the 10 s deadline settles background lookup and disposes
          // storage once while the writer and container stay alive.
          deadlineTimers.single.fire();
          await pumpEventQueue();
          expect(storageDisposes, 1);
          expect(deadlineTimers.single.isActive, isFalse);

          // A late value from the stalled restore starts no cover import and
          // leaves the committed membership intact.
          hungGate.complete(SubsonicProvider(server.client));
          await pumpEventQueue();
          expect(coverRequests, 0);
          final rows = {for (final r in await allTracks()) r.locator: r};
          expect(rows['hung-song']!.inLibrary, 1);
          expect(rows['hung-song']!.coverKey, isNull);
        },
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, duration, f) {
            if (duration == AccountBrowseRunner.defaultTimeout) {
              final manual = _ManualZoneTimer(duration, f);
              capturedTimers.add(manual);
              return manual;
            }
            return parent.createTimer(zone, duration, f);
          },
        ),
      );

      // Normal resolution also creates and cancels its deadline timer on exit.
      final successTimers = <(Duration, Timer)>[];
      await runZoned(
        () async {
          var okDisposes = 0;
          final okContainer = ProviderContainer(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              extensionRegistryProvider.overrideWithValue(
                ExtensionRegistry()..install(const [OnlineExtension()]),
              ),
              appPathsProvider.overrideWithValue(TestAppPaths.single(cacheDir)),
              currentReadRulesProvider.overrideWithValue(
                LibraryReadRules.defaults,
              ),
              cloudStorageProvider.overrideWith((ref, uid) async {
                ref.onDispose(() => okDisposes++);
                return SubsonicProvider(server.client);
              }),
            ],
          );
          addTearDown(okContainer.dispose);

          final resolved = await okContainer
              .read(browseTrackWriterProvider)
              .providerFor!(subsonicUid);
          await pumpEventQueue();
          expect((resolved! as SubsonicProvider).client, same(server.client));
          expect(okDisposes, 1);
          expect(
            successTimers.where(
              (entry) => entry.$1 == AccountBrowseRunner.defaultTimeout,
            ),
            hasLength(1),
          );
          expect(successTimers.where((entry) => entry.$2.isActive), isEmpty);
        },
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, duration, f) {
            final timer = parent.createTimer(zone, duration, f);
            successTimers.add((duration, timer));
            return timer;
          },
        ),
      );
    });

    test(
      'bounds background cover imports to four concurrent workers',
      () async {
        final server = Server(addTearDown);
        await server.start((r) => respond(r, data: {}));
        final gates = {
          for (var i = 1; i <= 5; i++) 'cap-$i': Completer<void>(),
        };
        final covers = _CountingCoverImport(db, 'unused', gates: gates);
        final coverWriter = BrowseTrackWriter(
          db,
          traitsOf: testTraitsOf,
          covers: covers,
          providerFor: (uid) => uid == subsonicUid ? server.provider : null,
          now: () => clock,
        );

        final result = await coverWriter.addToLibrary(subsonicUid, [
          for (var i = 1; i <= 5; i++)
            _subsonicItem(subsonicUid, 'cap-song-$i', coverRef: 'cap-$i'),
        ]);
        expect(result, (added: 5, already: 0, notRemote: 0));

        await covers.waitForDispatches(4);
        await pumpEventQueue();
        expect(covers.dispatchedRefs, hasLength(4));
        expect(covers.inFlight, 4);
        expect(covers.maxInFlight, 4);

        // Releasing one worker allows the 5th ref to start.
        gates['cap-1']!.complete();
        await covers.waitForDispatches(5);
        for (var i = 2; i <= 5; i++) {
          gates['cap-$i']!.complete();
        }
        await Future.wait(covers.loads);
        expect(covers.dispatchedRefs, hasLength(5));
        expect(covers.maxInFlight, 4);
        expect(covers.inFlight, 0);
      },
    );

    test(
      'CloudSongItem.frozen preserves every field and isolates all tag lists',
      () {
        final artists = ['Artist A'];
        final albumArtists = ['Album Artist A'];
        final genres = ['Jazz'];
        final composers = ['Composer A'];
        final original = CloudSongItem(
          accountUid: subsonicUid,
          locator: 'song-freeze',
          relPath: 'Album/01.flac',
          revision: 'rev-1',
          sizeBytes: 123456,
          serverTags: CloudSongTags(
            title: 'Frozen Song',
            coverRef: 'cov-99',
            album: 'Frozen Album',
            artists: artists,
            albumArtists: albumArtists,
            genres: genres,
            composers: composers,
            trackNo: 3,
            discNo: 2,
            year: 2024,
            durationMs: 185000,
            bitrate: 320,
            codec: 'flac',
          ),
        );

        final frozen = original.frozen();
        artists.add('Mutated');
        albumArtists.add('Mutated');
        genres.add('Mutated');
        composers.add('Mutated');

        expect(frozen.accountUid, subsonicUid);
        expect(frozen.locator, 'song-freeze');
        expect(frozen.relPath, 'Album/01.flac');
        expect(frozen.revision, 'rev-1');
        expect(frozen.sizeBytes, 123456);
        final tags = frozen.serverTags!;
        expect(tags.title, 'Frozen Song');
        expect(tags.coverRef, 'cov-99');
        expect(tags.album, 'Frozen Album');
        expect(tags.artists, ['Artist A']);
        expect(tags.albumArtists, ['Album Artist A']);
        expect(tags.genres, ['Jazz']);
        expect(tags.composers, ['Composer A']);
        expect(tags.trackNo, 3);
        expect(tags.discNo, 2);
        expect(tags.year, 2024);
        expect(tags.durationMs, 185000);
        expect(tags.bitrate, 320);
        expect(tags.codec, 'flac');
        expect(() => tags.artists.add('x'), throwsUnsupportedError);
        expect(() => tags.albumArtists.add('x'), throwsUnsupportedError);
        expect(() => tags.genres.add('x'), throwsUnsupportedError);
        expect(() => tags.composers.add('x'), throwsUnsupportedError);
      },
    );
  });

  group('SubsonicSongRefresh after ensureTrack with real fixtures', () {
    for (final vendor in ['navidrome', 'gonic']) {
      test(
        '$vendor: matches detail fingerprint, writes 0 updates when unchanged, and updates on detail change',
        () async {
          final albumJson = jsonDecode(
            File('test/fixtures/subsonic/$vendor/getAlbum.json')
                .readAsStringSync(),
          ) as Map<String, dynamic>;
          final albumObj =
              (albumJson['subsonic-response'] as Map<String, dynamic>)['album']
                  as Map<String, dynamic>;
          albumObj['id'] ??= 'al-1';
          albumObj['name'] ??= 'Divide 0';
          final songJson = jsonDecode(
            File('test/fixtures/subsonic/$vendor/getSong.json')
                .readAsStringSync(),
          ) as Map<String, dynamic>;
          final detailSong =
              (songJson['subsonic-response'] as Map<String, dynamic>)['song']
                  as Map<String, dynamic>;
          final expectedDetailRevision = SubsonicSong.fromJson(
            detailSong,
            detail: true,
          ).revision;
          expect(expectedDetailRevision, isNotNull);

          final server = Server(addTearDown);
          await server.start((r) {
            if (r.uri.path.endsWith('getAlbum.view')) {
              r.response
                ..headers.contentType = ContentType.json
                ..write(jsonEncode(albumJson));
            } else if (r.uri.path.endsWith('getSong.view')) {
              r.response
                ..headers.contentType = ContentType.json
                ..write(jsonEncode(songJson));
            } else {
              respond(r, data: {});
            }
          });

          final browse = SubsonicLibraryBrowse(
            SubsonicProvider(server.client),
            accountUid: subsonicUid,
          );
          final detail = (await browse.album(
            'al-1',
            cancel: CancelToken(),
          ) as Ok<CloudAlbumDetail, Object>).value;
          expect(detail.songs, isNotEmpty);
          final song = detail.songs.first;
          expect(song.revision, expectedDetailRevision);

          final ids = await writer.ensureTrack(subsonicUid, [song]);
          final stored = await trackById(ids.single.value);
          expect(stored.revision, expectedDetailRevision);

          await installUpdateCounter();
          final refresh = CloudSongRefresh(
            db,
            traitsOf: testTraitsOf,
            providerFor: (uid) => uid == subsonicUid ? server.provider : null,
            reportAuthFailed: (_) async {},
            covers: CloudCoverRefImport(
              db,
              'unused',
              importer: _FakeCoverImporter(),
            ),
          );
          await refresh.refresh(ids.single.value);

          expect(
            server.requests.where((r) => r.uri.path.endsWith('getSong.view')),
            hasLength(1),
          );
          expect(await updateCount(), 0);

          // Positive control: a changed detail field updates the row and revision.
          detailSong['title'] = 'Updated Detail Title';
          final changedRevision = SubsonicSong.fromJson(
            detailSong,
            detail: true,
          ).revision;
          expect(changedRevision, isNot(expectedDetailRevision));

          await refresh.refresh(ids.single.value);
          expect(
            server.requests.where((r) => r.uri.path.endsWith('getSong.view')),
            hasLength(2),
          );
          expect(await updateCount(), 1);
          final updated = await trackById(ids.single.value);
          expect(updated.title, 'Updated Detail Title');
          expect(updated.revision, changedRevision);
        },
      );
    }

    test('browse then refresh under custom artist splitting preserves identical derived names and album keys', () async {
      final customRules = LibraryReadRules(
        separators: const [';', '|'],
        keepWhole: const ['Duo/Band'],
      );
      final rawSong = <String, dynamic>{
        'id': 'split-1',
        'title': 'Split Track',
        'album': 'Split Album',
        'albumId': 'al-split',
        'artist': 'Alpha | Beta',
        'artists': [
          {'name': 'Alpha | Beta'},
        ],
        'albumArtist': 'Duo/Band',
        'albumArtists': [
          {'name': 'Duo/Band'},
        ],
        'genres': [
          {'name': 'Indie'},
        ],
        'duration': 200,
        'size': 5000,
        'suffix': 'flac',
        'bitRate': 900,
        'musicBrainzId': 'mb-initial',
        'replayGain': <String, Object?>{},
      };

      // Confirm default rules would diverge on both artist splitting and keep-whole.
      final defaultBuilt = buildServerTagsRow(
        sourceId: subsonicSourceId,
        sourceUid: subsonicUid,
        locator: 'split-1',
        sizeBytes: 5000,
        revision: 'r',
        now: clock,
        title: 'Split Track',
        artists: const ['Alpha | Beta'],
        album: 'Split Album',
        albumArtists: const ['Duo/Band'],
      );
      expect(
        defaultBuilt.names.lists[TrackNameTable.artists]!.map((n) => n.name),
        ['Alpha | Beta'],
      );
      expect(
        defaultBuilt.names.lists[TrackNameTable.albumArtists]!.map(
          (n) => n.name,
        ),
        ['Duo', 'Band'],
      );

      final server = Server(addTearDown);
      await server.start((r) {
        if (r.uri.path.endsWith('getAlbum.view')) {
          respond(
            r,
            data: {
              'album': {
                'id': 'al-split',
                'name': 'Split Album',
                'song': [rawSong],
              },
            },
          );
        } else if (r.uri.path.endsWith('getSong.view')) {
          respond(r, data: {'song': rawSong});
        } else {
          respond(r, data: {});
        }
      });

      final browse = SubsonicLibraryBrowse(
        SubsonicProvider(server.client),
        accountUid: subsonicUid,
      );
      final detail = (await browse.album(
        'al-split',
        cancel: CancelToken(),
      ) as Ok<CloudAlbumDetail, Object>).value;
      final customWriter = BrowseTrackWriter(
        db,
        traitsOf: testTraitsOf,
        now: () => clock,
        readRules: () => customRules,
      );
      final ids = await customWriter.ensureTrack(subsonicUid, detail.songs);
      final id = ids.single.value;

      final before = await trackById(id);
      final beforeArtists = (await db.select(db.trackArtists).get())
          .map((r) => r.artistName)
          .toList();
      final beforeAlbumArtists = (await db.select(db.trackAlbumArtists).get())
          .map((r) => r.artistName)
          .toList();
      expect(beforeArtists, ['Alpha', 'Beta']);
      expect(beforeAlbumArtists, ['Duo/Band']);
      expect(
        before.albumArtistKey,
        isNot(defaultBuilt.row.albumArtistKey.value),
      );

      // Change only an unrelated fingerprinted field so refresh must rebuild.
      rawSong['musicBrainzId'] = 'mb-changed';
      final refresh = CloudSongRefresh(
        db,
        traitsOf: testTraitsOf,
        providerFor: (uid) => uid == subsonicUid ? server.provider : null,
        reportAuthFailed: (_) async {},
        covers: CloudCoverRefImport(
          db,
          'unused',
          importer: _FakeCoverImporter(),
        ),
        readRules: () => customRules,
      );
      await refresh.refresh(id);

      final after = await trackById(id);
      expect(after.revision, isNot(before.revision));
      expect(
        (await db.select(db.trackArtists).get())
            .map((r) => r.artistName)
            .toList(),
        beforeArtists,
      );
      expect(
        (await db.select(db.trackAlbumArtists).get())
            .map((r) => r.artistName)
            .toList(),
        beforeAlbumArtists,
      );
      expect(after.albumArtistKey, before.albumArtistKey);
      expect(after.albumTitleKey, before.albumTitleKey);
      expect(after.albumBaseArtistKey, before.albumBaseArtistKey);
      expect(after.songKey, before.songKey);
    });
  });

  group('WebDAV ensureTrack, folder scope, promotion and scan continuity', () {
    test('outside live folder creates remote row with tags_version 0 and stem title', () async {
      await addRemoteLibraryFolder(db, webDavSourceId, 'Music', 'Music', 1000);

      final ids = await writer.ensureTrack(webDavUid, [
        _webDavItem(webDavUid, 'Other/01 - Track.flac'),
        _webDavItem(webDavUid, 'Music2/neighbor.mp3'),
        _webDavItem(webDavUid, 'Music 2/space-neighbor.mp3'),
      ]);
      expect(ids, hasLength(3));

      for (final (i, expectedTitle) in [
        '01 - Track',
        'neighbor',
        'space-neighbor',
      ].indexed) {
        final t = await trackById(ids[i].value);
        expect(t.status, TrackStatus.remote);
        expect(t.tagsVersion, 0);
        expect(t.title, expectedTitle);
        expect(t.inLibrary, 0);
        expect(t.lib, 0);
        expect(t.revision, '["fid",1024,"etag-1",1000]');
      }
    });

    test('concurrent hidden row inserted before upsert stays hidden outside live folders and promotes inside live folders', () async {
      late _ConcurrentHiddenInjector injector;
      final outsideDb = AppDatabase(
        NativeDatabase.memory(setup: configureConnection).interceptWith(
          injector = _ConcurrentHiddenInjector(
            sourceId: 1,
            targetLocator: 'Loose/outside.mp3',
          ),
        ),
      );
      addTearDown(outsideDb.close);

      final outSrcId = await addSource(
        outsideDb,
        kind: SourceKind.webdav,
        uid: 'dav-policy-out',
        name: 'WebDAV',
      );
      expect(outSrcId, 1);
      await addMount(outsideDb, outSrcId, root: 'https://dav.example/root');
      await addRemoteLibraryFolder(outsideDb, outSrcId, 'Music', 'Music', 1000);

      final outsideWriter = BrowseTrackWriter(
        outsideDb,
        traitsOf: testTraitsOf,
        now: () => 5000,
      );
      final outIds = await outsideWriter.ensureTrack('dav-policy-out', [
        _webDavItem('dav-policy-out', 'Loose/outside.mp3'),
      ]);
      expect(injector.injected, isTrue);
      final outsideRow = await (outsideDb.select(
        outsideDb.tracks,
      )..where((t) => t.id.equals(outIds.single.value))).getSingle();
      expect(outsideRow.status, TrackStatus.hidden);
      expect(outsideRow.missingSince, 999);

      late _ConcurrentHiddenInjector insideInjector;
      final insideDb = AppDatabase(
        NativeDatabase.memory(setup: configureConnection).interceptWith(
          insideInjector = _ConcurrentHiddenInjector(
            sourceId: 1,
            targetLocator: 'Music/inside.mp3',
          ),
        ),
      );
      addTearDown(insideDb.close);

      final inSrcId = await addSource(
        insideDb,
        kind: SourceKind.webdav,
        uid: 'dav-policy-in',
        name: 'WebDAV',
      );
      expect(inSrcId, 1);
      await addMount(insideDb, inSrcId, root: 'https://dav.example/root');
      await addRemoteLibraryFolder(insideDb, inSrcId, 'Music', 'Music', 1000);

      final insideWriter = BrowseTrackWriter(
        insideDb,
        traitsOf: testTraitsOf,
        now: () => 5000,
      );
      final inIds = await insideWriter.ensureTrack('dav-policy-in', [
        _webDavItem('dav-policy-in', 'Music/inside.mp3'),
      ]);
      expect(insideInjector.injected, isTrue);
      final insideRow = await (insideDb.select(
        insideDb.tracks,
      )..where((t) => t.id.equals(inIds.single.value))).getSingle();
      expect(insideRow.status, TrackStatus.present);
      expect(insideRow.missingSince, isNull);
    });

    test(
      'inside live folder creates present row with tags_version 0',
      () async {
        await addRemoteLibraryFolder(
          db,
          webDavSourceId,
          'Music',
          'Music',
          1000,
        );

        final ids = await writer.ensureTrack(webDavUid, [
          _webDavItem(webDavUid, 'Music/Album/02 - Echo.ogg'),
        ]);
        final t = await trackById(ids.single.value);
        expect(t.status, TrackStatus.present);
        expect(t.tagsVersion, 0);
        expect(t.title, '02 - Echo');
        expect(t.relPath, 'Music/Album/02 - Echo.ogg');
        expect(t.lib, 1);
      },
    );

    test(
      'account root live folder covers any WebDAV file as present',
      () async {
        await addRemoteLibraryFolder(db, webDavSourceId, '', '', 1000);

        final ids = await writer.ensureTrack(webDavUid, [
          _webDavItem(webDavUid, 'Anywhere/song.mp3'),
        ]);
        final t = await trackById(ids.single.value);
        expect(t.status, TrackStatus.present);
        expect(t.tagsVersion, 0);
        expect(t.lib, 1);
      },
    );

    test('addToLibrary handles WebDAV inside folder as notRemote and outside as added', () async {
      await addRemoteLibraryFolder(db, webDavSourceId, 'Music', 'Music', 1000);

      final result = await writer.addToLibrary(webDavUid, [
        _webDavItem(webDavUid, 'Music/in.mp3'),
        _webDavItem(webDavUid, 'Loose/out.mp3'),
      ]);
      expect(result, (added: 1, already: 0, notRemote: 1));

      final rows = {for (final r in await allTracks()) r.locator: r};
      expect(rows['Music/in.mp3']!.status, TrackStatus.present);
      expect(rows['Music/in.mp3']!.lib, 1);
      expect(rows['Loose/out.mp3']!.status, TrackStatus.remote);
      expect(rows['Loose/out.mp3']!.inLibrary, 1);
      expect(rows['Loose/out.mp3']!.lib, 1);
    });

    for (final initialStatus in [TrackStatus.hidden, TrackStatus.missing]) {
      test(
        'promotes $initialStatus WebDAV row to remote outside and present inside while preserving tags and user columns',
        () async {
          await addRemoteLibraryFolder(
            db,
            webDavSourceId,
            'Music',
            'Music',
            1000,
          );
          final outsideId = await addAgedTrack(
            db,
            webDavSourceId,
            'Other/old.mp3',
            initialStatus,
            at: 1000,
            rating: 60,
          );
          final insideId = await addAgedTrack(
            db,
            webDavSourceId,
            'Music/old.mp3',
            initialStatus,
            at: 1000,
            rating: 90,
          );
          final excludedInsideId = await addAgedTrack(
            db,
            webDavSourceId,
            'Music/excluded.mp3',
            initialStatus,
            at: 1000,
            rating: 75,
          );
          await db.customStatement(
            "UPDATE tracks SET title = 'Keep Tag', tags_version = 7 WHERE id IN (?, ?, ?)",
            [outsideId, insideId, excludedInsideId],
          );
          await db.customStatement(
            'UPDATE tracks SET excluded_at = 2500, in_library = 1 WHERE id IN (?, ?)',
            [outsideId, excludedInsideId],
          );

          final ids = await writer.ensureTrack(webDavUid, [
            _webDavItem(webDavUid, 'Other/old.mp3'),
            _webDavItem(webDavUid, 'Music/old.mp3'),
            _webDavItem(webDavUid, 'Music/excluded.mp3'),
          ]);
          expect(ids, [
            TrackId(outsideId),
            TrackId(insideId),
            TrackId(excludedInsideId),
          ]);

          final outTrack = await trackById(outsideId);
          expect(outTrack.status, TrackStatus.remote);
          expect(outTrack.missingSince, isNull);
          expect(outTrack.title, 'Keep Tag');
          expect(outTrack.tagsVersion, 7);
          expect(outTrack.rating, 60);
          expect(outTrack.excludedAt, 2500);
          expect(outTrack.inLibrary, 1);

          final inTrack = await trackById(insideId);
          expect(inTrack.status, TrackStatus.present);
          expect(inTrack.missingSince, isNull);
          expect(inTrack.title, 'Keep Tag');
          expect(inTrack.tagsVersion, 7);
          expect(inTrack.rating, 90);
          expect(inTrack.excludedAt, isNull);
          expect(inTrack.lib, 1);

          final excludedInTrack = await trackById(excludedInsideId);
          expect(excludedInTrack.status, TrackStatus.present);
          expect(excludedInTrack.missingSince, isNull);
          expect(excludedInTrack.title, 'Keep Tag');
          expect(excludedInTrack.tagsVersion, 7);
          expect(excludedInTrack.rating, 75);
          expect(excludedInTrack.excludedAt, 2500);
          expect(excludedInTrack.inLibrary, 1);

          // Outside target with in_library = 0 stays out of library after
          // ensureTrack alone and is added only by explicit addToLibrary.
          final nonMemberId = await addAgedTrack(
            db,
            webDavSourceId,
            'Other/non-member.mp3',
            initialStatus,
            at: 1000,
          );
          final ensuredNonMember = await writer.ensureTrack(webDavUid, [
            _webDavItem(webDavUid, 'Other/non-member.mp3'),
          ]);
          expect(ensuredNonMember, [TrackId(nonMemberId)]);
          final afterEnsure = await trackById(nonMemberId);
          expect(afterEnsure.status, TrackStatus.remote);
          expect(afterEnsure.inLibrary, 0);
          expect(afterEnsure.lib, 0);

          final addedNonMember = await writer.addToLibrary(webDavUid, [
            _webDavItem(webDavUid, 'Other/non-member.mp3'),
          ]);
          expect(addedNonMember, (added: 1, already: 0, notRemote: 0));
          final afterAdd = await trackById(nonMemberId);
          expect(afterAdd.inLibrary, 1);
          expect(afterAdd.lib, 1);
        },
      );

      test(
        'promotes $initialStatus Subsonic row to remote while preserving user columns',
        () async {
          final id = await addAgedTrack(
            db,
            subsonicSourceId,
            'sub-old',
            initialStatus,
            at: 1000,
            rating: 50,
          );
          await db.customStatement(
            "UPDATE tracks SET title = 'Sub Tag', scan_error = 'cloud_gone', "
            'excluded_at = 3200, in_library = 1 WHERE id = ?',
            [id],
          );

          final ids = await writer.ensureTrack(subsonicUid, [
            _subsonicItem(subsonicUid, 'sub-old', title: 'Ignored'),
          ]);
          expect(ids, [TrackId(id)]);

          final t = await trackById(id);
          expect(t.status, TrackStatus.remote);
          expect(t.missingSince, isNull);
          expect(t.scanError, isNull);
          expect(t.title, 'Sub Tag');
          expect(t.rating, 50);
          expect(t.excludedAt, 3200);
          expect(t.inLibrary, 1);

          // Subsonic row with in_library = 0 stays out of library after
          // ensureTrack alone and is added only by explicit addToLibrary.
          final nonMemberId = await addAgedTrack(
            db,
            subsonicSourceId,
            'sub-non-member',
            initialStatus,
            at: 1000,
          );
          final ensured = await writer.ensureTrack(subsonicUid, [
            _subsonicItem(subsonicUid, 'sub-non-member'),
          ]);
          expect(ensured, [TrackId(nonMemberId)]);
          final afterEnsure = await trackById(nonMemberId);
          expect(afterEnsure.status, TrackStatus.remote);
          expect(afterEnsure.inLibrary, 0);
          expect(afterEnsure.lib, 0);

          final added = await writer.addToLibrary(subsonicUid, [
            _subsonicItem(subsonicUid, 'sub-non-member'),
          ]);
          expect(added, (added: 1, already: 0, notRemote: 0));
          final afterAdd = await trackById(nonMemberId);
          expect(afterAdd.inLibrary, 1);
          expect(afterAdd.lib, 1);
        },
      );
    }

    test('never demotes present row even when outside live folders', () async {
      final davId = await addTrack(
        db,
        webDavSourceId,
        locator: 'Loose/present.mp3',
        title: 'Present Dav',
        status: TrackStatus.present,
      );
      final subId = await addTrack(
        db,
        subsonicSourceId,
        locator: 'sub-present',
        title: 'Present Sub',
        status: TrackStatus.present,
      );

      final davIds = await writer.ensureTrack(webDavUid, [
        _webDavItem(webDavUid, 'Loose/present.mp3'),
      ]);
      final subIds = await writer.ensureTrack(subsonicUid, [
        _subsonicItem(subsonicUid, 'sub-present'),
      ]);
      expect(davIds, [TrackId(davId)]);
      expect(subIds, [TrackId(subId)]);

      expect((await trackById(davId)).status, TrackStatus.present);
      expect((await trackById(subId)).status, TrackStatus.present);
    });

    test('concurrent addToLibrary and ensureTrack stay consistent including duplicate locators', () async {
      final items = [
        for (var i = 0; i < 10; i++)
          _subsonicItem(subsonicUid, 'conc-$i', title: 'Concurrent $i'),
        _subsonicItem(subsonicUid, 'conc-0', title: 'Duplicate 0'),
        _subsonicItem(subsonicUid, 'conc-5', title: 'Duplicate 5'),
      ];

      final results = await Future.wait([
        writer.addToLibrary(subsonicUid, items),
        writer.ensureTrack(subsonicUid, items),
        writer.addToLibrary(subsonicUid, items),
      ]);

      final add1 = results[0] as ({int added, int already, int notRemote});
      final ensuredIds = results[1] as List<TrackId>;
      final add2 = results[2] as ({int added, int already, int notRemote});

      expect(
        [add1, add2],
        unorderedEquals([
          (added: 10, already: 0, notRemote: 0),
          (added: 0, already: 10, notRemote: 0),
        ]),
      );

      final rows = await allTracks();
      expect(rows, hasLength(10));
      final locatorById = {for (final r in rows) r.id: r.locator};
      expect(ensuredIds, hasLength(items.length));
      expect(
        [for (final id in ensuredIds) locatorById[id.value]],
        [for (final item in items) item.locator],
      );
      expect(ensuredIds[0], ensuredIds[10]);
      expect(ensuredIds[5], ensuredIds[11]);

      for (final row in rows) {
        expect(row.status, TrackStatus.remote);
        expect(row.inLibrary, 1);
        expect(row.lib, 1);
      }
    });

    test('later library folder add and scan keeps row id, uid and seeded tags with zero unchanged updates', () async {
      final fixture = Fixture();
      addTearDown(fixture.db.close);
      final uid = await fixture.add();
      final source = await (fixture.db.select(
        fixture.db.sources,
      )..where((s) => s.uid.equals(uid))).getSingle();

      final modifiedAt = DateTime.utc(2026, 12, 11, 15, 33, 55);
      final entry = RemoteEntry(
        locator: 'Music/song.mp3',
        name: 'song.mp3',
        size: 2048,
        etag: 'e1',
        modifiedAt: modifiedAt,
        fileId: 'fid-1',
      );

      final browse = WebDavFolderBrowse(
        WebDavProvider(
          await dav_server.serve(addTearDown, (req) async {
            req.response.statusCode = 207;
            req.response.write(
              dav_server.multi(
                dav_server.item('Music/') +
                    dav_server.item(
                      'Music/song.mp3',
                      etag: 'e1',
                      extra:
                          '<getcontentlength>2048</getcontentlength>'
                          '<fileid>fid-1</fileid>'
                          '<getlastmodified>${HttpDate.format(modifiedAt)}</getlastmodified>',
                    ),
              ),
            );
            await req.response.close();
          }),
        ),
        accountUid: uid,
      );
      final page = (await browse.level(
        'Music',
        cancel: CancelToken(),
      ) as Ok<FolderBrowsePage, Object>).value;
      final browsedItem = page.files.single;

      final davWriter = BrowseTrackWriter(
        fixture.db,
        traitsOf: testTraitsOf,
        now: () => 5000,
      );
      final ensured = await davWriter.ensureTrack(uid, [browsedItem]);
      final before = await (fixture.db.select(
        fixture.db.tracks,
      )..where((t) => t.id.equals(ensured.single.value))).getSingle();
      expect(before.status, TrackStatus.remote);
      expect(before.lib, 0);
      expect(before.revision, remoteRevision(entry));

      // Seed a distinctive tag to verify promotion preserves tags on matching revision.
      await fixture.db.customStatement(
        "UPDATE tracks SET title = 'Seeded Distinctive Tag', "
        "artist = 'Seeded Artist', tags_version = 7 WHERE id = ?",
        [before.id],
      );

      await addRemoteLibraryFolder(
        fixture.db,
        source.id,
        'Music',
        'Music',
        6000,
      );
      fixture.probes['Music'] = const ScanProbe(caps: caps, rootEtag: 'r1');
      fixture.files['Music'] = [entry];

      await ListingRunner(fixture.db, fixture).run(uid, CancelToken());

      final rows = await fixture.db.select(fixture.db.tracks).get();
      expect(rows, hasLength(1));
      expect(rows.single.id, before.id);
      expect(rows.single.uid, before.uid);
      expect(rows.single.status, TrackStatus.present);
      expect(rows.single.lib, 1);
      expect(rows.single.title, 'Seeded Distinctive Tag');
      expect(rows.single.artist, 'Seeded Artist');
      expect(rows.single.tagsVersion, 7);

      // Re-scan the now-present unchanged file (forcing listing via new rootEtag) -> 0 updates.
      await installUpdateCounter(fixture.db);
      fixture.probes['Music'] = const ScanProbe(caps: caps, rootEtag: 'r2');
      await ListingRunner(fixture.db, fixture).run(uid, CancelToken());
      expect(await updateCount(fixture.db), 0);
    });

    test(
      'addToLibrary applies album grouping rules to Subsonic rows',
      () async {
        final groupedWriter = BrowseTrackWriter(
          db,
          traitsOf: testTraitsOf,
          now: () => clock,
          runLibraryPasses: (keys) => library_passes.runLibraryPasses(
            db,
            grouping: const AlbumGrouping(byAlbumArtist: false, byYear: true),
            baseTitleKeys: keys,
          ),
        );
        await groupedWriter.addToLibrary(subsonicUid, [
          CloudSongItem(
            accountUid: subsonicUid,
            locator: 'grp-1',
            relPath: '',
            serverTags: const CloudSongTags(
              title: 'Track 1',
              artists: ['Artist A'],
              album: 'Shared Album',
              year: 2021,
            ),
          ),
        ]);
        final row = (await allTracks()).single;
        expect(row.albumArtistKey, '');
        expect(
          row.albumTitleKey,
          albumTitleKeyWith(
            baseTitleKey: groupKey('Shared Album'),
            byYear: true,
            year: 2021,
          ),
        );
      },
    );

    test(
      'addToLibrary batches cover_src detail writes for large Subsonic adds',
      () async {
        final detailCounter = _DetailInsertCounter();
        final countedDb = AppDatabase(
          NativeDatabase.memory(setup: configureConnection)
              .interceptWith(detailCounter),
        );
        addTearDown(countedDb.close);
        final src = await addSource(
          countedDb,
          kind: SourceKind.subsonic,
          uid: 'sub-batch',
        );
        await countedDb
            .into(countedDb.sourceMounts)
            .insert(
              SourceMountsCompanion.insert(sourceId: Value(src), addedAt: 1000),
            );
        final batchWriter = BrowseTrackWriter(
          countedDb,
          traitsOf: testTraitsOf,
          now: () => 5000,
        );
        final items = [
          for (var i = 0; i < 600; i++)
            _subsonicItem('sub-batch', 'song-$i', coverRef: 'art-${i % 20}'),
        ];
        await batchWriter.addToLibrary('sub-batch', items);

        expect(detailCounter.detailInserts, lessThanOrEqualTo(10));
        final detailRows = await countedDb.select(countedDb.trackDetails).get();
        expect(detailRows, hasLength(600));
      },
    );

    test('background cover import rethrows programming Errors instead of swallowing them', () async {
      final covers = _CountingCoverImport(
        db,
        'unused',
        importer: _FakeCoverImporter(),
      );
      final writerWithBug = BrowseTrackWriter(
        db,
        traitsOf: testTraitsOf,
        covers: covers,
        providerFor: (_) => throw StateError('resolver-bug'),
        now: () => clock,
      );
      final uncaught = Completer<Object>();
      await runZonedGuarded(
        () async {
          await writerWithBug.addToLibrary(subsonicUid, [
            _subsonicItem(subsonicUid, 'bug-1', coverRef: 'art-bug'),
          ]);
          await pumpEventQueue();
        },
        (error, _) {
          if (!uncaught.isCompleted) uncaught.complete(error);
        },
      );
      expect(
        await uncaught.future.timeout(const Duration(seconds: 1)),
        isA<StateError>(),
      );
    });

    test('per-item cover import rethrows programming Errors instead of swallowing them', () async {
      final server = Server(addTearDown);
      await server.start((r) => respond(r, data: {}));
      final covers = _CountingCoverImport(
        db,
        'unused',
        importer: _FakeCoverImporter(),
        throwOnRef: 'art-bug',
        throwError: StateError('cover-load-bug'),
      );
      final writerWithBug = BrowseTrackWriter(
        db,
        traitsOf: testTraitsOf,
        covers: covers,
        providerFor: (uid) => uid == subsonicUid ? server.provider : null,
        now: () => clock,
      );
      final uncaught = Completer<Object>();
      await runZonedGuarded(
        () async {
          await writerWithBug.addToLibrary(subsonicUid, [
            _subsonicItem(subsonicUid, 'bug-load-1', coverRef: 'art-bug'),
          ]);
          await pumpEventQueue();
        },
        (error, _) {
          if (!uncaught.isCompleted) uncaught.complete(error);
        },
      );
      expect(
        await uncaught.future.timeout(const Duration(seconds: 1)),
        isA<StateError>(),
      );
    });

    test('ensureTrack and addToLibrary without runLibraryPasses do not regroup local albums', () async {
      final localSource = await addSource(
        db,
        kind: SourceKind.local,
        uid: 'local-1',
        name: 'Local',
      );
      final baseKey = groupKey('Shared Album');
      Future<int> insertLocal(String locator, int year) async {
        final id = await addTrack(
          db,
          localSource,
          locator: locator,
          title: 'Local $year',
          now: 1000,
        );
        await db.customStatement(
          'UPDATE tracks SET album=?, album_base_title_key=?, album_title_key=?, '
          'artist=?, album_artist=?, album_artist_key=?, year=? WHERE id=?',
          [
            'Shared Album',
            baseKey,
            baseKey,
            'Artist A',
            'Artist A',
            groupKey('Artist A'),
            year,
            id,
          ],
        );
        return id;
      }

      final id2020 = await insertLocal('/music/2020.flac', 2020);
      final id2024 = await insertLocal('/music/2024.flac', 2024);

      const customGrouping = AlbumGrouping(byAlbumArtist: false, byYear: true);
      await library_passes.runLibraryPasses(
        db,
        grouping: customGrouping,
        baseTitleKeys: {baseKey},
      );

      final key2020 = albumTitleKeyWith(
        baseTitleKey: baseKey,
        byYear: true,
        year: 2020,
      );
      final key2024 = albumTitleKeyWith(
        baseTitleKey: baseKey,
        byYear: true,
        year: 2024,
      );
      expect((await trackById(id2020)).albumTitleKey, key2020);
      expect((await trackById(id2024)).albumTitleKey, key2024);
      expect((await trackById(id2020)).albumArtistKey, '');

      // Playing or adding a browsed song without a wired runner must not
      // fall back to default grouping and merge the user's split local albums.
      await writer.ensureTrack(subsonicUid, [
        _subsonicItem(
          subsonicUid,
          'sub-shared-1',
          album: 'Shared Album',
          artists: const ['Artist A'],
          albumArtists: const ['Artist A'],
        ),
      ]);
      expect((await trackById(id2020)).albumTitleKey, key2020);
      expect((await trackById(id2024)).albumTitleKey, key2024);
      expect((await trackById(id2020)).albumArtistKey, '');

      await writer.addToLibrary(subsonicUid, [
        _subsonicItem(
          subsonicUid,
          'sub-shared-2',
          album: 'Shared Album',
          artists: const ['Artist A'],
          albumArtists: const ['Artist A'],
        ),
      ]);
      expect((await trackById(id2020)).albumTitleKey, key2020);
      expect((await trackById(id2024)).albumTitleKey, key2024);
      expect((await trackById(id2020)).albumArtistKey, '');
    });

    test('failed grouping pass after commit keeps addToLibrary result, starts covers, and logs warning', () async {
      final server = Server(addTearDown);
      await server.start((r) {
        if (r.uri.path.endsWith('getCoverArt.view')) {
          r.response
            ..headers.set('content-type', 'image/png')
            ..add([137, 80, 78, 71]);
        } else {
          respond(r, data: {});
        }
      });
      final importer = _FakeCoverImporter();
      final covers = _CountingCoverImport(db, 'unused', importer: importer);
      final logs = <LogRecord>[];
      final sub = Logger.root.onRecord.listen(logs.add);
      addTearDown(sub.cancel);

      final failingWriter = BrowseTrackWriter(
        db,
        traitsOf: testTraitsOf,
        covers: covers,
        providerFor: (uid) => uid == subsonicUid ? server.provider : null,
        now: () => clock,
        runLibraryPasses: (_) async {
          throw const FileSystemException('transient grouping failure');
        },
      );

      final added = await failingWriter.addToLibrary(subsonicUid, [
        _subsonicItem(
          subsonicUid,
          'grp-fail-1',
          album: 'Broken Pass Album',
          coverRef: 'cov-after-fail',
        ),
      ]);
      expect(added, (added: 1, already: 0, notRemote: 0));
      await covers.waitForDispatches(1);
      await Future.wait(covers.loads);
      expect(covers.dispatchedRefs, ['cov-after-fail']);
      expect(
        logs.any(
          (r) =>
              r.level == Level.WARNING &&
              r.message.contains('FileSystemException'),
        ),
        isTrue,
      );

      final row = (await allTracks()).single;
      expect(row.inLibrary, 1);
      expect(row.lib, 1);

      // ensureTrack also returns committed ids if grouping fails operationally.
      final ids = await failingWriter.ensureTrack(subsonicUid, [
        _subsonicItem(subsonicUid, 'grp-fail-2', album: 'Broken Pass Album'),
      ]);
      expect(ids, hasLength(1));

      // A later grouping pass repairs the album keys cleanly.
      const custom = AlbumGrouping(byAlbumArtist: false, byYear: true);
      await library_passes.runLibraryPasses(
        db,
        grouping: custom,
        baseTitleKeys: {groupKey('Broken Pass Album')},
      );
      expect((await trackById(row.id)).albumArtistKey, '');
    });

    test('browseTrackWriterProvider runs library grouping and split rules like a scan', () async {
      final cacheDir = await Directory.systemTemp.createTemp('browse-grp-');
      addTearDown(() => cacheDir.delete(recursive: true));
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          extensionRegistryProvider.overrideWithValue(
            ExtensionRegistry()..install(const [OnlineExtension()]),
          ),
          appPathsProvider.overrideWithValue(TestAppPaths.single(cacheDir)),
          currentReadRulesProvider.overrideWithValue(
            LibraryReadRules(separators: const ['~']),
          ),
          currentAlbumGroupingProvider.overrideWithValue(
            const AlbumGrouping(byAlbumArtist: false, byYear: true),
          ),
        ],
      );
      addTearDown(container.dispose);

      final provided = container.read(browseTrackWriterProvider);
      await provided.addToLibrary(subsonicUid, [
        CloudSongItem(
          accountUid: subsonicUid,
          locator: 'prov-grp-1',
          relPath: '',
          serverTags: const CloudSongTags(
            title: 'Duet 2020',
            artists: ['Alpha ~ Beta'],
            album: 'Browsed Album',
            albumArtists: ['Artist A'],
            year: 2020,
          ),
        ),
        CloudSongItem(
          accountUid: subsonicUid,
          locator: 'prov-grp-2',
          relPath: '',
          serverTags: const CloudSongTags(
            title: 'Duet 2024',
            artists: ['Alpha ~ Beta'],
            album: 'Browsed Album',
            albumArtists: ['Artist A'],
            year: 2024,
          ),
        ),
      ]);

      final rows = {for (final t in await allTracks()) t.locator: t};
      final r2020 = rows['prov-grp-1']!;
      final r2024 = rows['prov-grp-2']!;
      expect(r2020.albumArtistKey, '');
      expect(r2024.albumArtistKey, '');
      expect(
        r2020.albumTitleKey,
        albumTitleKeyWith(
          baseTitleKey: groupKey('Browsed Album'),
          byYear: true,
          year: 2020,
        ),
      );
      expect(
        r2024.albumTitleKey,
        albumTitleKeyWith(
          baseTitleKey: groupKey('Browsed Album'),
          byYear: true,
          year: 2024,
        ),
      );
      final artists = await (db.select(
        db.trackArtists,
      )..where((a) => a.trackId.equals(r2020.id))).get();
      expect(artists.map((a) => a.artistName), ['Alpha', 'Beta']);
    });

    test('ensureTrack imports Subsonic covers for new and existing tracks missing cover_key', () async {
      final server = Server(addTearDown);
      await server.start((r) {
        if (r.uri.path.endsWith('getCoverArt.view')) {
          r.response
            ..headers.set('content-type', 'image/png')
            ..add([137, 80, 78, 71]);
        } else {
          respond(r, data: const {});
        }
      });

      final importer = _FakeCoverImporter();
      final covers = _CountingCoverImport(
        db,
        'unused-out-dir',
        importer: importer,
      );
      final coverWriter = BrowseTrackWriter(
        db,
        traitsOf: testTraitsOf,
        now: () => clock,
        covers: covers,
        providerFor: (uid) => uid == subsonicUid ? server.provider : null,
      );

      // 1. New browsed track played via ensureTrack imports its cover.
      final ids1 = await coverWriter.ensureTrack(subsonicUid, [
        _subsonicItem(
          subsonicUid,
          'play-cov-1',
          title: 'Played Song',
          coverRef: 'al-play-1',
        ),
      ]);
      await covers.waitForDispatches(1);
      await Future.wait(covers.loads);
      expect(covers.dispatchedRefs, ['al-play-1']);
      expect((await trackById(ids1.single.value)).coverKey, 'cov-key-1');

      // 2. Existing row missing cover_key and cover_src gets backfilled and imported.
      final existingId = await addTrack(
        db,
        subsonicSourceId,
        locator: 'play-cov-existing',
        status: TrackStatus.remote,
      );
      final ids2 = await coverWriter.ensureTrack(subsonicUid, [
        _subsonicItem(
          subsonicUid,
          'play-cov-existing',
          title: 'Existing Song',
          coverRef: 'al-play-2',
        ),
      ]);
      expect(ids2.single.value, existingId);
      await covers.waitForDispatches(2);
      await Future.wait(covers.loads);
      expect(covers.dispatchedRefs, ['al-play-1', 'al-play-2']);
      expect((await trackById(existingId)).coverKey, 'cov-key-2');
    });

    test('ensureTrack persists WebDAV sidecar lrc and imports browsed sidecar cover', () async {
      final importer = _FakeCoverImporter();
      final fetchedCovers = <String>[];
      final provider = _FakeWebDavCoverProvider((locator) async {
        fetchedCovers.add(locator);
        return Ok(Uint8List.fromList([137, 80, 78, 71]));
      });
      final sidecarCovers = CloudSidecarCoverImport(
        db,
        'unused-out-dir',
        importer: importer,
      );
      final davWriter = BrowseTrackWriter(
        db,
        traitsOf: testTraitsOf,
        now: () => clock,
        sidecarCovers: sidecarCovers,
        providerFor: (uid) => uid == webDavUid ? provider : null,
      );

      final item = CloudSongItem(
        accountUid: webDavUid,
        locator: 'Gapless/Part 1.flac',
        relPath: 'Gapless/Part 1.flac',
        revision: '["fid-1",4096,"etag-1",1000]',
        sizeBytes: 4096,
        lrcLocator: 'Gapless/Part 1.lrc',
        lrcRevision: '["lrc-1",120,"etag-lrc",1000]',
        coverLocator: 'Gapless/cover.jpg',
        coverRevision: '["cov-1",2048,"etag-cov",1000]',
      );
      final ids = await davWriter.ensureTrack(webDavUid, [item]);
      await pumpEventQueue();
      for (var i = 0; i < 20 && importer.completed == 0; i++) {
        await pumpEventQueue();
      }

      final row = await trackById(ids.single.value);
      final details = await (db.select(
        db.trackDetails,
      )..where((d) => d.trackId.equals(row.id))).getSingle();
      expect(details.lrcLocator, 'Gapless/Part 1.lrc');
      expect(details.lrcRevision, '["lrc-1",120,"etag-lrc",1000]');
      expect(details.coverSrc, contains('Gapless/cover.jpg'));
      expect(fetchedCovers, ['Gapless/cover.jpg']);
      expect(row.coverKey, 'cov-key-1');
    });

    test('ensureTrack backfills missing sidecars on existing WebDAV row, refreshes changed remote sidecars, and preserves scanned present ownership', () async {
      final importer = _FakeCoverImporter();
      var returnBytes = false;
      final fetchedCovers = <String>[];
      final clearedLrc = <(String, String)>[];
      final provider = _FakeWebDavCoverProvider((locator) async {
        fetchedCovers.add(locator);
        if (!returnBytes) return const Ok(null);
        return Ok(Uint8List.fromList([137, 80, 78, 71]));
      });
      final sidecarCovers = CloudSidecarCoverImport(
        db,
        'unused-out-dir',
        importer: importer,
      );
      final davWriter = BrowseTrackWriter(
        db,
        traitsOf: testTraitsOf,
        now: () => clock,
        sidecarCovers: sidecarCovers,
        providerFor: (uid) => uid == webDavUid ? provider : null,
        onLrcUpdated: (uid, loc) => clearedLrc.add((uid, loc)),
      );

      // 1. Existing remote WebDAV row initially has no sidecars at all.
      final existingId = await addTrack(
        db,
        webDavSourceId,
        locator: 'Loose/existing.flac',
        status: TrackStatus.remote,
      );

      // Re-browse 1: backfills sidecars at rev-1, cover download returns empty.
      await davWriter.ensureTrack(webDavUid, [
        const CloudSongItem(
          accountUid: webDavUid,
          locator: 'Loose/existing.flac',
          relPath: 'Loose/existing.flac',
          revision: 'rev-audio-1',
          lrcLocator: 'Loose/existing.lrc',
          lrcRevision: 'lrc-rev-1',
          coverLocator: 'Loose/cover.jpg',
          coverRevision: 'cov-rev-1',
          sidecarsListed: true,
        ),
      ]);
      await pumpEventQueue();
      for (var i = 0; i < 10 && fetchedCovers.isEmpty; i++) {
        await pumpEventQueue();
      }
      var details = await (db.select(
        db.trackDetails,
      )..where((d) => d.trackId.equals(existingId))).getSingle();
      expect(details.lrcLocator, 'Loose/existing.lrc');
      expect(details.lrcRevision, 'lrc-rev-1');
      expect(details.coverSrc, contains('cov-rev-1'));
      expect((await trackById(existingId)).coverKey, isNull);

      // Re-browse 2: cover rev-2 returns valid bytes + lyrics rev-2 updates.
      returnBytes = true;
      await davWriter.ensureTrack(webDavUid, [
        const CloudSongItem(
          accountUid: webDavUid,
          locator: 'Loose/existing.flac',
          relPath: 'Loose/existing.flac',
          revision: 'rev-audio-1',
          lrcLocator: 'Loose/existing.lrc',
          lrcRevision: 'lrc-rev-2',
          coverLocator: 'Loose/cover.jpg',
          coverRevision: 'cov-rev-2',
          sidecarsListed: true,
        ),
      ]);
      for (var i = 0; i < 30 && importer.completed == 0; i++) {
        await pumpEventQueue();
      }
      details = await (db.select(
        db.trackDetails,
      )..where((d) => d.trackId.equals(existingId))).getSingle();
      expect(details.lrcRevision, 'lrc-rev-2');
      expect(details.coverSrc, contains('cov-rev-2'));
      expect((await trackById(existingId)).coverKey, 'cov-key-1');
      expect(clearedLrc, contains((webDavUid, 'Loose/existing.lrc')));

      // Re-browse 3: cover rev-3 invalidates the old cover_key and imports new art.
      await davWriter.ensureTrack(webDavUid, [
        const CloudSongItem(
          accountUid: webDavUid,
          locator: 'Loose/existing.flac',
          relPath: 'Loose/existing.flac',
          revision: 'rev-audio-1',
          lrcLocator: 'Loose/existing.lrc',
          lrcRevision: 'lrc-rev-2',
          coverLocator: 'Loose/cover.jpg',
          coverRevision: 'cov-rev-3',
          sidecarsListed: true,
        ),
      ]);
      for (var i = 0; i < 30 && importer.completed < 2; i++) {
        await pumpEventQueue();
      }
      expect((await trackById(existingId)).coverKey, 'cov-key-2');

      // Re-browse 4: removing both cover and lrc sidecars clears track_details
      // and invalidates cover_key atomically.
      await davWriter.ensureTrack(webDavUid, [
        const CloudSongItem(
          accountUid: webDavUid,
          locator: 'Loose/existing.flac',
          relPath: 'Loose/existing.flac',
          revision: 'rev-audio-1',
          lrcLocator: null,
          coverLocator: null,
          sidecarsListed: true,
        ),
      ]);
      details = await (db.select(
        db.trackDetails,
      )..where((d) => d.trackId.equals(existingId))).getSingle();
      expect(details.lrcLocator, isNull);
      expect(details.lrcRevision, isNull);
      expect(details.coverSrc, isNull);
      expect((await trackById(existingId)).coverKey, isNull);

      // 2. Scanned present Library row keeps its scanned sidecar ownership.
      await addRemoteLibraryFolder(db, webDavSourceId, 'Lib', 'Lib', 1000);
      final scannedId = await addTrack(
        db,
        webDavSourceId,
        locator: 'Lib/scanned.flac',
        status: TrackStatus.present,
      );
      await (db.update(db.tracks)..where((t) => t.id.equals(scannedId))).write(
        const TracksCompanion(coverKey: Value('scanned-key')),
      );
      await upsertTrackDetails(
        db,
        TrackDetailsCompanion(
          trackId: Value(scannedId),
          lrcLocator: const Value('Lib/scanned.lrc'),
          lrcRevision: const Value('scan-lrc-rev'),
          coverSrc: const Value('["Lib/cover.jpg","scan-cov-rev"]'),
        ),
      );

      await davWriter.ensureTrack(webDavUid, [
        const CloudSongItem(
          accountUid: webDavUid,
          locator: 'Lib/scanned.flac',
          relPath: 'Lib/scanned.flac',
          revision: 'rev-scanned',
          lrcLocator: 'Lib/scanned.lrc',
          lrcRevision: 'browse-lrc-rev',
          coverLocator: 'Lib/cover.jpg',
          coverRevision: 'browse-cov-rev',
          sidecarsListed: true,
        ),
      ]);
      await pumpEventQueue();
      final scannedDetails = await (db.select(
        db.trackDetails,
      )..where((d) => d.trackId.equals(scannedId))).getSingle();
      expect(scannedDetails.lrcRevision, 'scan-lrc-rev');
      expect(scannedDetails.coverSrc, '["Lib/cover.jpg","scan-cov-rev"]');
      expect((await trackById(scannedId)).coverKey, 'scanned-key');
    });

    test('ensureTrack cover cap always prioritizes the selected priorityIndex song', () async {
      final importer = _FakeCoverImporter();
      final fetchedCovers = <String>[];
      final provider = _FakeWebDavCoverProvider((locator) async {
        fetchedCovers.add(locator);
        return Ok(Uint8List.fromList([137, 80, 78, 71]));
      });
      final sidecarCovers = CloudSidecarCoverImport(
        db,
        'unused-out-dir',
        importer: importer,
      );
      final davWriter = BrowseTrackWriter(
        db,
        traitsOf: testTraitsOf,
        now: () => clock,
        sidecarCovers: sidecarCovers,
        providerFor: (uid) => uid == webDavUid ? provider : null,
      );

      final items = [
        for (var i = 0; i < 20; i++)
          CloudSongItem(
            accountUid: webDavUid,
            locator: 'Many/track-$i.flac',
            relPath: 'Many/track-$i.flac',
            coverLocator: 'Many/cover-$i.jpg',
            coverRevision: 'rev-$i',
            sidecarsListed: true,
          ),
      ];

      final ids = await davWriter.ensureTrack(
        webDavUid,
        items,
        priorityIndex: 17,
      );
      for (
        var i = 0;
        i < 60 && importer.completed < maxBrowseEnsureCoverImports;
        i++
      ) {
        await pumpEventQueue();
      }

      expect(fetchedCovers, hasLength(maxBrowseEnsureCoverImports));
      expect(fetchedCovers, contains('Many/cover-17.jpg'));
      expect((await trackById(ids[17].value)).coverKey, isNotNull);
    });

    test('Subsonic ensureTrack skips ReplayGain backfill when revision mismatches and preserves other keys when matching', () async {
      final ids = await writer.ensureTrack(subsonicUid, [
        const CloudSongItem(
          accountUid: subsonicUid,
          locator: 'rg-track',
          relPath: '',
          revision: 'rev-current',
          serverTags: CloudSongTags(title: 'Song'),
        ),
      ]);
      final trackId = ids.single.value;

      // Stale cache item with a different revision must not backfill RG.
      await writer.ensureTrack(subsonicUid, [
        const CloudSongItem(
          accountUid: subsonicUid,
          locator: 'rg-track',
          relPath: '',
          revision: 'rev-stale',
          serverTags: CloudSongTags(title: 'Song', rgTrackGain: -7.0),
        ),
      ]);
      var detail = await (db.select(
        db.trackDetails,
      )..where((d) => d.trackId.equals(trackId))).getSingleOrNull();
      expect(detail?.extraTags, isNull);

      // Compact browse item with null revision must also not backfill onto a
      // fingerprinted row.
      await writer.ensureTrack(subsonicUid, [
        const CloudSongItem(
          accountUid: subsonicUid,
          locator: 'rg-track',
          relPath: '',
          revision: null,
          serverTags: CloudSongTags(title: 'Song', rgTrackGain: -7.0),
        ),
      ]);
      detail = await (db.select(
        db.trackDetails,
      )..where((d) => d.trackId.equals(trackId))).getSingleOrNull();
      expect(detail?.extraTags, isNull);

      // Matching revision merges RG into an existing extra_tags blob without
      // losing description.
      await upsertTrackDetails(
        db,
        TrackDetailsCompanion(
          trackId: Value(trackId),
          extraTags: Value(encodeExtraTags(description: 'Keep me')),
        ),
      );
      await writer.ensureTrack(subsonicUid, [
        const CloudSongItem(
          accountUid: subsonicUid,
          locator: 'rg-track',
          relPath: '',
          revision: 'rev-current',
          serverTags: CloudSongTags(
            title: 'Song',
            rgTrackGain: -6.5,
            rgAlbumGain: -6.0,
          ),
        ),
      ]);
      detail = await (db.select(
        db.trackDetails,
      )..where((d) => d.trackId.equals(trackId))).getSingleOrNull();
      final decoded = decodeExtraTags(detail?.extraTags);
      expect(decoded.description, 'Keep me');
      expect(decoded.rgTrackGain, -6.5);
      expect(decoded.rgTrackKind, ReplayGainKind.rg);
      expect(decoded.rgAlbumGain, -6.0);
      expect(decoded.rgAlbumKind, ReplayGainKind.rg);
    });
  });
}

class _FakeWebDavCoverProvider extends Fake implements StorageProvider {
  _FakeWebDavCoverProvider(this._onCover);

  final Future<Result<Uint8List?, SourceError>> Function(String locator)
  _onCover;

  @override
  Future<Result<Uint8List?, SourceError>> fetchCover(
    String locator, {
    required CancelToken cancel,
  }) => _onCover(locator);
}

class _DetailInsertCounter extends QueryInterceptor {
  int detailInserts = 0;

  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    if (statement.contains('track_details')) detailInserts++;
    return super.runInsert(executor, statement, args);
  }
}
