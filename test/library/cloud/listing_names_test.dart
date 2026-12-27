import 'dart:convert';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart' hide TrackEdits;
import 'package:hilody/src/library/data/cloud/enrich_runner.dart';
import 'package:hilody/src/library/data/cloud/listing_runner.dart';
import 'package:hilody/src/library/data/edits/track_edits_service.dart';
import 'package:hilody/src/library/data/edits/track_edits_store.dart';
import 'package:hilody/src/library/data/edits/track_rebuilder.dart';
import 'package:hilody/src/library/domain/cloud/network_rules.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/domain/scan/native_failure.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/domain/tags/track_edit_op.dart';
import 'package:hilody/src/library/domain/tags/track_edits.dart';
import 'package:hilody/src/library/state/cloud/cloud_sync_controller.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody_source_api/hilody_source_api.dart';

import '../../support/test_cloud_connections.dart';
import 'fixture.dart';

RemoteEntry entry({
  String path = 'a/01.mp3',
  String? title = 'Yesterday',
  String? artist = 'The Beatles',
  int? seconds = 125,
  int size = 1,
}) => RemoteEntry(
  locator: path,
  name: path.split('/').last,
  fileId: '1',
  size: size,
  title: title,
  artist: artist,
  duration: seconds == null ? null : Duration(seconds: seconds),
);

void main() {
  late Fixture f;
  late String uid;
  Future<Track> row() => f.db.select(f.db.tracks).getSingle();
  Future<List<String>> artists() async => [
    for (final r
        in await f.db
            .customSelect(
              'SELECT artist_name FROM track_artists ORDER BY position',
            )
            .get())
      r.read<String>('artist_name'),
  ];
  Future<void> list([RemoteEntry? e]) async {
    if (e != null) f.files['a'] = [e];
    await ListingRunner(f.db, f).run(uid, CancelToken(), full: true);
  }

  Future<void> read([TagFields? fields, NativeFailure? error]) => EnrichRunner(
    f.db,
    (t, _) async => TagRead(path: t.locator, fields: fields, error: error),
  ).run(uid, CancelToken());

  Future<void> edit(TrackEditField field, String? value) async {
    await upsertTrackEdit(
      f.db,
      trackUid: (await row()).uid,
      edits: TrackEdits({field: value}),
      sourceKind: TrackEditSourceKind.file,
      now: 1,
    );
  }

  Future<void> forbidTrackWrites() async {
    for (final op in ['UPDATE', 'INSERT', 'DELETE']) {
      await f.db.customStatement(
        'CREATE TRIGGER guard_$op BEFORE $op ON tracks '
        "BEGIN SELECT RAISE(ABORT,'unexpected write'); END",
      );
    }
  }

  setUp(() async {
    f = Fixture();
    addTearDown(f.db.close);
    uid = await f.add();
    await f.repo.addLibraryFolder(uid, 'a');
    f.probes['a'] = const ScanProbe(caps: caps);
  });

  test('a new row is named as from tags until they are read', () async {
    await list(entry());
    final track = await row();
    expect(track.title, 'Yesterday');
    expect(track.titleSearch, searchForm('Yesterday'));
    expect(track.titleSort, sortForm('Yesterday'));
    expect(
      track.songKey,
      songKey(title: 'Yesterday', artists: ['The Beatles']),
    );
    expect(track.nameKey, groupKey('01'));
    expect(track.artist, 'The Beatles');
    expect(track.artistSearch, searchForm('The Beatles'));
    expect(track.durationMs, 125000);
    expect(track.tagsVersion, 0);
    expect(await artists(), ['The Beatles']);
  });

  test('a listing with no names keeps the file name and writes once', () async {
    await list(entry(title: null, artist: null, seconds: null));
    expect((await row()).title, '01');
    expect((await row()).artist, isNull);
    await forbidTrackWrites();
    await list();
  });

  test('the same names are not written again', () async {
    await list(entry(title: '  Yesterday  '));
    await forbidTrackWrites();
    await list();
  });

  test('an unread row follows the listing', () async {
    await list(entry());
    final before = await row();
    await list(entry(title: 'Help!', artist: 'Beatles', seconds: 100));
    final track = await row();
    expect(track.id, before.id);
    expect(track.addedAt, before.addedAt);
    expect(track.title, 'Help!');
    expect(track.durationMs, 100000);
    expect(await artists(), ['Beatles']);
  });

  test('a renamed file keeps the listed title', () async {
    await list(entry());
    final id = (await row()).id;
    await list(entry(path: 'a/02.mp3'));
    final track = await row();
    expect(track.id, id);
    expect(track.title, 'Yesterday');
    expect(track.nameKey, groupKey('02'));
  });

  test('a replaced file takes the listed names, not the file name', () async {
    await list(entry());
    await list(entry(size: 2, title: 'Help!'));
    expect((await row()).title, 'Help!');
  });

  test('the first tag read replaces the listed names', () async {
    await list(entry());
    await read(
      const TagFields(title: 'Tag', artists: ['Queen'], durationMs: 5),
    );
    final track = await row();
    expect((track.title, track.artist, track.durationMs), ('Tag', 'Queen', 5));
    expect(await artists(), ['Queen']);
  });

  test('a blank tag keeps the listed names', () async {
    await list(entry());
    await read(const TagFields(album: 'Help!'));
    final track = await row();
    expect(
      (track.title, track.artist, track.album, track.durationMs),
      ('Yesterday', 'The Beatles', 'Help!', 125000),
    );
    expect(await artists(), ['The Beatles']);
  });

  test('a file whose tags cannot be read keeps the listed names', () async {
    await list(entry());
    await read(null, const NativeFailure(kind: 'corrupt', transient: false));
    final track = await row();
    expect(track.scanError, 'corrupt');
    expect((track.title, track.artist), ('Yesterday', 'The Beatles'));
  });

  test('a listing never renames a read row', () async {
    await list(entry());
    await read(const TagFields(title: 'Tag'));
    await list(entry(title: 'Help!'));
    expect((await row()).title, 'Tag');
    // A rename can queue the read row again.
    await f.db.customUpdate(
      'UPDATE tracks SET tags_version=0, codec=?',
      variables: [const Variable('mp3')],
      updates: {f.db.tracks},
    );
    await list(entry(title: 'Other'));
    expect((await row()).title, 'Tag');
  });

  test('a listing never renames an edited row', () async {
    await list(entry());
    await edit(TrackEditField.comment, 'mine');
    await forbidTrackWrites();
    await list(entry(title: 'Help!'));
    expect((await row()).title, 'Yesterday');
  });

  test('a read fills only the fields the user left alone', () async {
    await list(entry());
    await edit(TrackEditField.artist, null);
    await read(const TagFields());
    final track = await row();
    expect(track.title, 'Yesterday');
    expect(track.artist, isNull);
    expect(await artists(), isEmpty);
  });

  group('an edit made before a blank read stands on the listed names', () {
    Future<void> save({
      Map<TrackEditField, String?> set = const {},
      Set<TrackEditField> unlock = const {},
    }) async {
      await TrackEditsService(
        db: f.db,
        rebuilderOf: (_) => TagTrackRebuilder(() => LibraryReadRules.defaults),
        grouping: () => AlbumGrouping.defaults,
        runLibraryPasses: (_) async {},
        traitsOf: testTraitsOf,
        now: () => 9,
      ).save([
        TrackEditOp(TrackId((await row()).id), set: set, unlock: unlock),
      ]);
    }

    Future<void> expectListed() async {
      final track = await row();
      expect((track.title, track.artist), ('Yesterday', 'The Beatles'));
      expect(await artists(), ['The Beatles']);
    }

    test('when it is taken back', () async {
      await list(entry());
      await save(set: {TrackEditField.title: 'Mine'});
      await read(const TagFields(codec: 'MP3'));
      expect((await row()).title, 'Mine');
      await save(unlock: {TrackEditField.title});
      await expectListed();
    });

    test('when another field is edited', () async {
      await list(entry());
      await save(set: {TrackEditField.genre: 'Rock'});
      await read(const TagFields(codec: 'MP3'));
      await save(set: {TrackEditField.comment: 'mine'});
      await expectListed();
    });

    test('when the file is renamed', () async {
      await list(entry());
      await save(set: {TrackEditField.genre: 'Rock'});
      await read(const TagFields(codec: 'MP3'));
      await list(entry(path: 'a/02.mp3'));
      await expectListed();
    });

    test('but never on the old file name', () async {
      RemoteEntry plain(String path) =>
          entry(path: path, title: null, artist: null, seconds: null);
      await list(plain('a/01.mp3'));
      await save(set: {TrackEditField.genre: 'Rock'});
      await read(const TagFields(codec: 'MP3'));
      await list(plain('a/02.mp3'));
      expect((await row()).title, '02');
    });
  });

  test('a second read of blank tags keeps the listed names', () async {
    await list(entry());
    await read(const TagFields(codec: 'MP3'));
    // As after a newer version of the tag pass.
    await f.db.customUpdate(
      'UPDATE tracks SET tags_version=tags_version-1',
      updates: {f.db.tracks},
    );
    await read(const TagFields(codec: 'MP3'));
    final track = await row();
    expect(
      (track.title, track.artist, track.durationMs),
      ('Yesterday', 'The Beatles', 125000),
    );
  });

  test('a listed artist outlives the read after a file rename', () async {
    await list(entry(title: null));
    await read(const TagFields(codec: 'MP3'));
    await list(entry(path: 'a/02.mp3', title: null));
    await read(const TagFields(codec: 'MP3'));
    final track = await row();
    expect((track.title, track.artist), ('02', 'The Beatles'));
  });

  group('a full rescan', () {
    var metered = false;
    CloudSyncController controller() {
      final connections = testCloudConnections((_, _) => f);
      final sync = CloudSyncController(
        f.db,
        () => connections,
        (_) => EnrichRunner(f.db, (t, _) async => TagRead(path: t.locator)),
        network: () => CloudNetwork(metered: metered, useMeteredData: false),
        interval: () => const Duration(days: 1),
        maintenance: () async {},
      );
      addTearDown(sync.dispose);
      return sync;
    }

    Future<void> seedNode() => f.db.customStatement(
      'INSERT INTO remote_scan_nodes(source_id,node_key,revision,listed_gen) '
      "SELECT id,'a','walked',1 FROM sources",
    );
    Future<int> nodes() async =>
        (await f.db.select(f.db.remoteScanNodes).get()).length;

    setUp(() async {
      metered = false;
      // Skipped while its etag stands.
      f.probes['a'] = const ScanProbe(caps: caps, rootEtag: 'same');
      f.files['a'] = [entry()];
      final cursor = ScanCursor(
        caps: caps,
        folders: {
          'a': FolderCursor(rootEtag: 'same', gen: 1, fullAt: DateTime.now()),
        },
      );
      await f.db.customStatement('UPDATE source_mounts SET scan_cursor=?', [
        jsonEncode(cursor.toJson()),
      ]);
      await seedNode();
    });

    test('forgets the walk once per press', () async {
      final sync = controller();
      await sync.trigger(uid);
      expect(await nodes(), 1);
      metered = true;
      await sync.fullRescan(uid);
      expect(await nodes(), 0);
      await seedNode();
      metered = false;
      await sync.trigger(uid);
      expect(await nodes(), 1);
    });

    test('walks again after a failed pass and a restart', () async {
      f.probeError = const SourceError(SourceErrorKind.unreachable);
      await controller().fullRescan(uid);
      f.probeError = null;
      expect(await f.db.select(f.db.tracks).get(), isEmpty);
      await controller().trigger(uid);
      expect((await row()).title, 'Yesterday');
    });
  });
}
