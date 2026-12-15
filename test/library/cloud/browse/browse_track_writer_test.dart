import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/database/remote_library_folders.dart';
import 'package:kanaru/src/foundation/async/cancel_token.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/library/data/cloud/browse/browse_track_writer.dart';
import 'package:kanaru/src/library/data/cloud/listing_runner.dart';
import 'package:kanaru/src/library/data/cloud/subsonic/subsonic_cover_import.dart';
import 'package:kanaru/src/library/data/cloud/subsonic/subsonic_song_refresh.dart';
import 'package:kanaru/src/library/data/scan/native_cover_import.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/storage/data/subsonic/browse/subsonic_library_browse.dart';
import 'package:kanaru/src/storage/data/subsonic/subsonic_provider.dart';
import 'package:kanaru/src/storage/data/webdav/browse/webdav_folder_browse.dart';
import 'package:kanaru/src/storage/domain/cloud/browse/cloud_cards.dart';
import 'package:kanaru/src/storage/domain/cloud/remote_entry.dart';
import 'package:kanaru/src/storage/domain/cloud/scan_probe.dart';

import '../../../database/support/test_db.dart';
import '../../../storage/subsonic/server.dart';
import '../fixture.dart';

class _FakeCoverImporter implements CoverImporter {
  _FakeCoverImporter({this.fail = false});

  final bool fail;
  int imports = 0;
  final importedKeys = <String>[];
  final _done = <Completer<void>>[];

  Future<void> waitFor(int count) async {
    while (imports < count) {
      final c = Completer<void>();
      _done.add(c);
      await c.future;
    }
  }

  @override
  Future<CoverImportResult> import({
    required String path,
    required String outDir,
    Object? crop,
  }) async {
    imports++;
    final key = 'cov-key-$imports';
    for (final c in _done.toList()) {
      if (!c.isCompleted) c.complete();
    }
    _done.clear();
    if (fail) throw StateError('import failed');
    importedKeys.add(key);
    return CoverImportResult.done(key: key);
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

  Future<int> installUpdateCounter() async {
    await db.customStatement('CREATE TEMP TABLE track_updates (id INTEGER)');
    await db.customStatement(
      'CREATE TEMP TRIGGER count_track_updates AFTER UPDATE ON tracks '
      'BEGIN INSERT INTO track_updates VALUES (NEW.id); END',
    );
    return 0;
  }

  Future<int> updateCount() async =>
      (await db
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
    writer = BrowseTrackWriter(db, now: () => clock);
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

    test('preserves null revision when listing lacked fields', () async {
      final ids = await writer.ensureTrack(subsonicUid, [
        _subsonicItem(subsonicUid, 'compact-1', revision: null),
      ]);
      expect((await trackById(ids.single.value)).revision, isNull);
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

    test('addToLibrary enforces count bounds 1..1000', () async {
      await expectLater(
        writer.addToLibrary(subsonicUid, const []),
        throwsArgumentError,
      );
      final tooMany = [
        for (var i = 0; i < maxBrowseLibraryAdd + 1; i++)
          _subsonicItem(subsonicUid, 'over-$i'),
      ];
      await expectLater(
        writer.addToLibrary(subsonicUid, tooMany),
        throwsArgumentError,
      );
      expect(await allTracks(), isEmpty);
    });

    test(
      'failure mid-transaction rolls back all inserts in addToLibrary',
      () async {
        await db.customStatement(
          'CREATE TEMP TRIGGER abort_membership BEFORE UPDATE OF in_library ON tracks '
          "WHEN NEW.in_library = 1 BEGIN SELECT RAISE(ABORT, 'mid-tx failure'); END",
        );
        final album = [
          for (var i = 0; i < 20; i++)
            _subsonicItem(
              subsonicUid,
              'fail-$i',
              title: 'Song $i',
              coverRef: 'cov-$i',
            ),
        ];
        await expectLater(
          writer.addToLibrary(subsonicUid, album),
          throwsA(anything),
        );
        expect(await allTracks(), isEmpty);
        expect(await db.select(db.trackArtists).get(), isEmpty);
        expect(await db.select(db.trackDetails).get(), isEmpty);
      },
    );

    test('failure mid-batch rolls back ensureTrack completely', () async {
      await db.customStatement(
        'CREATE TEMP TRIGGER abort_second BEFORE INSERT ON tracks '
        "WHEN NEW.locator = 'bad-2' BEGIN SELECT RAISE(ABORT, 'second failed'); END",
      );
      await expectLater(
        writer.ensureTrack(subsonicUid, [
          _subsonicItem(subsonicUid, 'good-1', coverRef: 'cov-1'),
          _subsonicItem(subsonicUid, 'bad-2', coverRef: 'cov-2'),
        ]),
        throwsA(anything),
      );
      expect(await allTracks(), isEmpty);
      expect(await db.select(db.trackArtists).get(), isEmpty);
      expect(await db.select(db.trackDetails).get(), isEmpty);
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

    test(
      'addToLibrary imports distinct Subsonic cover refs in background',
      () async {
        final server = Server();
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
        final covers = SubsonicCoverImport(db, 'unused', importer: importer);
        final coverWriter = BrowseTrackWriter(
          db,
          covers: covers,
          clientFor: (uid) => uid == subsonicUid ? server.client : null,
          now: () => clock,
        );

        final result = await coverWriter.addToLibrary(subsonicUid, [
          _subsonicItem(subsonicUid, 'c-1', coverRef: 'art-A'),
          _subsonicItem(subsonicUid, 'c-2', coverRef: 'art-A'),
          _subsonicItem(subsonicUid, 'c-3', coverRef: 'art-B'),
          _subsonicItem(subsonicUid, 'c-4', coverRef: null),
        ]);
        expect(result, (added: 4, already: 0, notRemote: 0));

        await importer.waitFor(2);
        // Let the post-import DB update settle.
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final coverRequests = server.params
            .where((p) => p.containsKey('id'))
            .map((p) => p['id'])
            .toSet();
        expect(coverRequests, {'art-A', 'art-B'});

        final rows = {for (final r in await allTracks()) r.locator: r};
        expect(rows['c-1']!.coverKey, isNotNull);
        expect(rows['c-2']!.coverKey, rows['c-1']!.coverKey);
        expect(rows['c-3']!.coverKey, isNotNull);
        expect(rows['c-4']!.coverKey, isNull);
      },
    );

    test('addToLibrary ignores background cover import errors', () async {
      final server = Server();
      await server.start((r) {
        r.response.statusCode = 500;
      });
      final importer = _FakeCoverImporter(fail: true);
      final covers = SubsonicCoverImport(db, 'unused', importer: importer);
      final coverWriter = BrowseTrackWriter(
        db,
        covers: covers,
        clientFor: (uid) => uid == subsonicUid ? server.client : null,
        now: () => clock,
      );

      final result = await coverWriter.addToLibrary(subsonicUid, [
        _subsonicItem(subsonicUid, 'err-1', coverRef: 'art-fail'),
      ]);
      expect(result, (added: 1, already: 0, notRemote: 0));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect((await allTracks()).single.inLibrary, 1);
    });
  });

  group('SubsonicSongRefresh after ensureTrack with real fixtures', () {
    for (final vendor in ['navidrome', 'gonic']) {
      test('$vendor: refresh after ensureTrack writes 0 updates', () async {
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

        final server = Server();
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
        expect(song.revision, isNotNull);

        final ids = await writer.ensureTrack(subsonicUid, [song]);
        await installUpdateCounter();

        final refresh = SubsonicSongRefresh(
          db,
          clientFor: (uid) => uid == subsonicUid ? server.client : null,
          reportAuthFailed: (_) async {},
          covers: SubsonicCoverImport(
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
      });
    }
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
        'promotes $initialStatus WebDAV row to remote outside and present inside without changing tags',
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
          await db.customStatement(
            "UPDATE tracks SET title = 'Keep Tag', tags_version = 7 WHERE id IN (?, ?)",
            [outsideId, insideId],
          );

          final ids = await writer.ensureTrack(webDavUid, [
            _webDavItem(webDavUid, 'Other/old.mp3'),
            _webDavItem(webDavUid, 'Music/old.mp3'),
          ]);
          expect(ids, [TrackId(outsideId), TrackId(insideId)]);

          final outTrack = await trackById(outsideId);
          expect(outTrack.status, TrackStatus.remote);
          expect(outTrack.missingSince, isNull);
          expect(outTrack.title, 'Keep Tag');
          expect(outTrack.tagsVersion, 7);
          expect(outTrack.rating, 60);
          expect(outTrack.inLibrary, 0);

          final inTrack = await trackById(insideId);
          expect(inTrack.status, TrackStatus.present);
          expect(inTrack.missingSince, isNull);
          expect(inTrack.title, 'Keep Tag');
          expect(inTrack.tagsVersion, 7);
          expect(inTrack.rating, 90);
          expect(inTrack.lib, 1);
        },
      );

      test('promotes $initialStatus Subsonic row to remote', () async {
        final id = await addAgedTrack(
          db,
          subsonicSourceId,
          'sub-old',
          initialStatus,
          at: 1000,
          rating: 50,
        );
        await db.customStatement(
          "UPDATE tracks SET title = 'Sub Tag', scan_error = 'cloud_gone' WHERE id = ?",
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
      });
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

    test(
      'concurrent addToLibrary and ensureTrack on same items stay consistent',
      () async {
        final items = [
          for (var i = 0; i < 10; i++)
            _subsonicItem(subsonicUid, 'conc-$i', title: 'Concurrent $i'),
        ];

        final results = await Future.wait([
          writer.addToLibrary(subsonicUid, items),
          writer.ensureTrack(subsonicUid, items),
          writer.addToLibrary(subsonicUid, items),
        ]);

        final add1 = results[0] as ({int added, int already, int notRemote});
        final ensuredIds = results[1] as List<TrackId>;
        final add2 = results[2] as ({int added, int already, int notRemote});

        expect(ensuredIds, hasLength(10));
        expect(add1.added + add2.added, 10);
        expect(add1.already + add2.already, 10);
        expect(add1.notRemote, 0);
        expect(add2.notRemote, 0);

        final rows = await allTracks();
        expect(rows, hasLength(10));
        for (final row in rows) {
          expect(row.status, TrackStatus.remote);
          expect(row.inLibrary, 1);
          expect(row.lib, 1);
        }
      },
    );

    test('later library folder add and scan keeps row id and uid', () async {
      final fixture = Fixture();
      addTearDown(fixture.db.close);
      final uid = await fixture.add();
      final source = await (fixture.db.select(
        fixture.db.sources,
      )..where((s) => s.uid.equals(uid))).getSingle();

      final entry = RemoteEntry(
        locator: 'Music/song.mp3',
        name: 'song.mp3',
        size: 2048,
        etag: '"e1"',
        modifiedAt: DateTime.fromMillisecondsSinceEpoch(2000, isUtc: true),
        fileId: 'fid-1',
      );
      final davWriter = BrowseTrackWriter(fixture.db, now: () => 5000);
      final ensured = await davWriter.ensureTrack(uid, [
        _webDavItem(
          uid,
          entry.locator,
          revision: webDavEntryRevision(entry),
          sizeBytes: entry.size,
        ),
      ]);
      final before = await (fixture.db.select(
        fixture.db.tracks,
      )..where((t) => t.id.equals(ensured.single.value))).getSingle();
      expect(before.status, TrackStatus.remote);
      expect(before.lib, 0);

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
    });
  });
}
