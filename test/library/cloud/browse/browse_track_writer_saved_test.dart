import 'dart:async';

import 'package:drift/drift.dart' show Value, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart' hide SavedItems;
import 'package:hilody/src/library/data/cloud/browse/browse_track_writer.dart';
import 'package:hilody/src/library/data/cloud/subsonic/subsonic_cover_import.dart';
import 'package:hilody/src/library/data/cloud/subsonic/subsonic_song_refresh.dart';
import 'package:hilody/src/library/data/favorites_repository.dart';
import 'package:hilody/src/library/data/membership/membership_writes.dart';
import 'package:hilody/src/library/data/membership/saved_item_store.dart';
import 'package:hilody/src/library/data/playlists/playlist_repository.dart';
import 'package:hilody/src/library/data/scan/native_cover_import.dart';
import 'package:hilody/src/library/domain/membership/saved_items.dart';
import 'package:hilody/src/library/domain/playlists/playlist_ids.dart';
import 'package:hilody/src/library/domain/tags/extra_tags.dart';
import 'package:hilody/src/media/domain/track_id.dart';

import 'package:hilody_source_api/hilody_source_api.dart';

import '../../../database/support/test_db.dart';
import '../../../library/ui/membership/membership_invariant.dart';
import '../../../storage/subsonic/server.dart';

import '../../../support/test_cloud_connections.dart';

CloudSongItem _song(
  String accountUid,
  String locator, {
  String? title,
  String artist = 'The Weeknd',
  String album = 'After Hours',
  String? coverRef,
  String? revision,
  int? year,
  int? trackNo,
  String? genre,
  int? bitrate,
  String? codec,
  double? rgTrackGain,
  double? rgTrackPeak,
  double? rgAlbumGain,
  double? rgAlbumPeak,
}) => CloudSongItem(
  accountUid: accountUid,
  locator: locator,
  relPath: '',
  revision: revision,
  serverTags: CloudSongTags(
    title: title ?? 'Song $locator',
    artists: [artist],
    album: album,
    albumArtists: [artist],
    genres: genre == null ? const [] : [genre],
    coverRef: coverRef,
    year: year,
    trackNo: trackNo,
    bitrate: bitrate,
    codec: codec,
    durationMs: 200000,
    rgTrackGain: rgTrackGain,
    rgTrackPeak: rgTrackPeak,
    rgAlbumGain: rgAlbumGain,
    rgAlbumPeak: rgAlbumPeak,
  ),
);

const _albumSnap = SavedItemSnapshot(
  title: 'After Hours',
  artistLine: 'The Weeknd',
  year: 2020,
  trackCount: 2,
  capped: false,
);

const _playlistSnap = SavedItemSnapshot(
  title: 'Road Trip',
  artistLine: '',
  trackCount: 2,
  capped: false,
);

class _FakeBrowseTrackWriter implements BrowseTrackWriter {
  int saveCalls = 0;
  int refreshCalls = 0;
  int savePlaylistCalls = 0;
  int undoPlaylistCalls = 0;

  @override
  Future<SavedItemSave> saveItem(
    String accountUid, {
    required String kind,
    required String remoteId,
    required SavedItemSnapshot snapshot,
    required List<CloudSongItem> songs,
    required bool complete,
    required bool capped,
  }) async {
    saveCalls++;
    return (added: songs.length, already: 0, capped: capped);
  }

  @override
  Future<SavedItemSave?> refreshSavedItem(
    String accountUid, {
    required String kind,
    required String remoteId,
    required SavedItemSnapshot snapshot,
    required List<CloudSongItem> songs,
    required bool complete,
    required bool capped,
  }) async {
    refreshCalls++;
    return (added: 0, already: songs.length, capped: capped);
  }

  @override
  Future<SavedBrowsePlaylist> saveAsNewPlaylist(
    String accountUid, {
    required String name,
    required List<CloudSongItem> songs,
  }) async {
    savePlaylistCalls++;
    return SavedBrowsePlaylist(playlistUid: 'pl-1', trackCount: songs.length);
  }

  @override
  Future<bool> undoSaveAsNewPlaylist(
    String playlistUid,
    Iterable<TrackId> addedToLibrary,
  ) async {
    undoPlaylistCalls++;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late AppDatabase db;
  late BrowseTrackWriter writer;
  late SavedItemStore savedItems;
  late int clock;
  late String accountUid;
  late int sourceId;

  setUp(() async {
    db = openTestDb();
    clock = 1000;
    accountUid = 'sub-1';
    sourceId = await addSource(
      db,
      kind: SourceKind.subsonic,
      uid: accountUid,
      name: 'Navidrome Home',
      root: 'http://192.168.1.10:4533',
    );
    await addMount(db, sourceId, root: 'http://192.168.1.10:4533');
    writer = BrowseTrackWriter(db, traitsOf: testTraitsOf, now: () => clock);
    savedItems = SavedItemStore(db);
  });

  tearDown(() => db.close());

  Future<Map<String, Track>> tracksByLocator() async {
    final rows = await db.select(db.tracks).get();
    return {for (final r in rows) r.locator: r};
  }

  group('BrowseTrackWriter saved items', () {
    test('saveItem ensures tracks and saves album atomically with deduplication and grouping pass', () async {
      final groupedKeys = <Set<String>>[];
      final passingWriter = BrowseTrackWriter(
        db,
        traitsOf: testTraitsOf,
        now: () => clock,
        runLibraryPasses: (keys) async => groupedKeys.add(keys),
      );

      final s1 = _song(accountUid, 's-1', title: 'Blinding Lights');
      final s1Dup = _song(accountUid, 's-1', title: 'Duplicate Ignored');
      final s2 = _song(accountUid, 's-2', title: 'Save Your Tears');

      final result = await passingWriter.saveItem(
        accountUid,
        kind: SavedItemKind.album,
        remoteId: 'al-1',
        snapshot: _albumSnap,
        songs: [s1, s1Dup, s2],
        complete: true,
        capped: false,
      );

      expect(result, (added: 2, already: 0, capped: false));
      expect(groupedKeys, hasLength(1));
      expect(
        await savedItems.savedRemoteIds(accountUid, SavedItemKind.album, [
          'al-1',
        ]),
        {'al-1'},
      );
      final rows = await tracksByLocator();
      expect(rows.keys, unorderedEquals(['s-1', 's-2']));
      expect(rows['s-1']!.title, 'Blinding Lights');
      expect(rows['s-1']!.inLibrary, 1);
      expect(rows['s-2']!.inLibrary, 1);
      await expectLibraryMembershipInvariant(db);
      await expectSavedItemInvariant(db);

      // Second save reports all tracks already in Library.
      clock += 100;
      final second = await passingWriter.saveItem(
        accountUid,
        kind: SavedItemKind.album,
        remoteId: 'al-1',
        snapshot: _albumSnap,
        songs: [s1, s2],
        complete: true,
        capped: false,
      );
      expect(second, (added: 0, already: 2, capped: false));
    });

    test(
      'saveItem validates kind, count, locator, and account before committing',
      () async {
        final s1 = _song(accountUid, 's-1');
        await expectLater(
          () => writer.saveItem(
            accountUid,
            kind: SavedItemKind.artist,
            remoteId: 'ar-1',
            snapshot: _albumSnap,
            songs: [s1],
            complete: true,
            capped: false,
          ),
          throwsArgumentError,
        );
        await expectLater(
          () => writer.saveItem(
            accountUid,
            kind: SavedItemKind.album,
            remoteId: 'al-empty',
            snapshot: _albumSnap,
            songs: const [],
            complete: true,
            capped: false,
          ),
          throwsArgumentError,
        );
        await expectLater(
          () => writer.saveItem(
            accountUid,
            kind: SavedItemKind.album,
            remoteId: 'al-over',
            snapshot: _albumSnap,
            songs: [
              for (var i = 0; i < maxBrowseLibraryAdd + 1; i++)
                _song(accountUid, 'over-$i'),
            ],
            complete: false,
            capped: true,
          ),
          throwsArgumentError,
        );
        await expectLater(
          () => writer.saveItem(
            accountUid,
            kind: SavedItemKind.album,
            remoteId: 'al-bad-loc',
            snapshot: _albumSnap,
            songs: [_song(accountUid, '')],
            complete: true,
            capped: false,
          ),
          throwsArgumentError,
        );
        await expectLater(
          () => writer.saveItem(
            accountUid,
            kind: SavedItemKind.album,
            remoteId: 'al-bad-acct',
            snapshot: _albumSnap,
            songs: [_song('other-uid', 's-1')],
            complete: true,
            capped: false,
          ),
          throwsArgumentError,
        );
        expect(await db.select(db.tracks).get(), isEmpty);
        expect(await db.select(db.savedItems).get(), isEmpty);
      },
    );

    test('refreshSavedItem returns null with zero track writes for unsaved, empty, or tombstoned items', () async {
      final s1 = _song(accountUid, 'u-1');
      final s2 = _song(accountUid, 'u-2');

      // Unsaved item: writes nothing.
      final unsaved = await writer.refreshSavedItem(
        accountUid,
        kind: SavedItemKind.album,
        remoteId: 'al-unsaved',
        snapshot: _albumSnap,
        songs: [s1, s2],
        complete: true,
        capped: false,
      );
      expect(unsaved, isNull);
      expect(await db.select(db.tracks).get(), isEmpty);

      // Save, then un-save (tombstoned in undo window): refresh writes nothing.
      await writer.saveItem(
        accountUid,
        kind: SavedItemKind.playlistRemote,
        remoteId: 'pl-1',
        snapshot: _playlistSnap,
        songs: [s1],
        complete: true,
        capped: false,
      );
      clock += 50;
      final receipt = await savedItems.unsave((
        sourceUid: accountUid,
        kind: SavedItemKind.playlistRemote,
        remoteId: 'pl-1',
      ), clock);
      expect(receipt, isNotNull);

      clock += 50;
      final whileUnsaved = await writer.refreshSavedItem(
        accountUid,
        kind: SavedItemKind.playlistRemote,
        remoteId: 'pl-1',
        snapshot: _playlistSnap,
        songs: [s1, s2],
        complete: true,
        capped: false,
      );
      expect(whileUnsaved, isNull);
      final rows = await tracksByLocator();
      expect(rows.keys, ['u-1']);
      expect(rows['u-1']!.inLibrary, 0);

      // Undo un-save, then empty refresh is a no-op.
      await savedItems.undoUnsave(receipt!, clock + 10);
      final emptyRefresh = await writer.refreshSavedItem(
        accountUid,
        kind: SavedItemKind.playlistRemote,
        remoteId: 'pl-1',
        snapshot: _playlistSnap,
        songs: const [],
        complete: true,
        capped: false,
      );
      expect(emptyRefresh, isNull);
      await expectLibraryMembershipInvariant(db);
      await expectSavedItemInvariant(db);
    });

    test('refreshSavedItem adds new songs, skips tombstoned removals, and drops removed songs only when complete and uncapped', () async {
      final s1 = _song(accountUid, 'r-1');
      final s2 = _song(accountUid, 'r-2');
      final s3 = _song(accountUid, 'r-3');
      final s4 = _song(accountUid, 'r-4');

      await writer.saveItem(
        accountUid,
        kind: SavedItemKind.playlistRemote,
        remoteId: 'pl-ref',
        snapshot: _playlistSnap,
        songs: [s1, s2],
        complete: true,
        capped: false,
      );

      // User removes s2 individually -> row is tombstoned.
      final s2Id = TrackId((await tracksByLocator())['r-2']!.id);
      clock += 100;
      await db.transaction(() => removeRemoteWrite(db, [s2Id], clock));

      // Capped refresh with [s1, s2, s3]: adds s3, does NOT re-add tombstoned s2,
      // does NOT drop anything.
      clock += 100;
      final cappedRefresh = await writer.refreshSavedItem(
        accountUid,
        kind: SavedItemKind.playlistRemote,
        remoteId: 'pl-ref',
        snapshot: const SavedItemSnapshot(
          title: 'Road Trip',
          artistLine: '',
          trackCount: 3,
          capped: true,
        ),
        songs: [s1, s2, s3],
        complete: true, // forced false by capped: true
        capped: true,
      );
      expect(cappedRefresh, (added: 1, already: 2, capped: true));
      var rows = await tracksByLocator();
      expect(rows['r-1']!.inLibrary, 1);
      expect(rows['r-2']!.inLibrary, 0);
      expect(rows['r-3']!.inLibrary, 1);

      // Complete uncapped refresh with [s3, s4]: adds s4, drops r-1's row (r-1 stays in Library).
      clock += 100;
      final completeRefresh = await writer.refreshSavedItem(
        accountUid,
        kind: SavedItemKind.playlistRemote,
        remoteId: 'pl-ref',
        snapshot: const SavedItemSnapshot(
          title: 'Road Trip',
          artistLine: '',
          trackCount: 2,
          capped: false,
        ),
        songs: [s3, s4],
        complete: true,
        capped: false,
      );
      expect(completeRefresh, (added: 1, already: 1, capped: false));
      rows = await tracksByLocator();
      expect(rows['r-1']!.inLibrary, 1);
      expect(rows['r-4']!.inLibrary, 1);

      final liveRows = await db
          .customSelect(
            'SELECT t.locator FROM saved_item_tracks sit '
            'JOIN saved_items si ON si.id = sit.saved_item_id '
            'JOIN tracks t ON t.id = sit.track_id '
            'WHERE si.uid = ? AND sit.deleted_at IS NULL',
            variables: [
              Variable.withString(
                savedItemUid(
                  accountUid,
                  SavedItemKind.playlistRemote,
                  'pl-ref',
                ),
              ),
            ],
          )
          .get();
      expect(
        liveRows.map((r) => r.read<String>('locator')),
        unorderedEquals(['r-3', 'r-4']),
      );
      await expectLibraryMembershipInvariant(db);
      await expectSavedItemInvariant(db);
    });

    test('saved item of a tombstoned Subsonic account can still be un-saved and undone by uid', () async {
      final s1 = _song(accountUid, 'tomb-1');
      await writer.saveItem(
        accountUid,
        kind: SavedItemKind.album,
        remoteId: 'al-tomb',
        snapshot: _albumSnap,
        songs: [s1],
        complete: true,
        capped: false,
      );

      // Tombstone the Subsonic source row (simulating account removal).
      await (db.update(db.sources)..where((s) => s.uid.equals(accountUid)))
          .write(const SourcesCompanion(deletedAt: Value(2000)));

      final ref = (
        sourceUid: accountUid,
        kind: SavedItemKind.album,
        remoteId: 'al-tomb',
      );
      expect(
        await savedItems.savedRemoteIds(accountUid, SavedItemKind.album, [
          'al-tomb',
        ]),
        {'al-tomb'},
      );
      expect(await savedItems.unsaveImpact(ref), (leaving: 1, total: 1));

      final receipt = await savedItems.unsave(ref, 2100);
      expect(receipt, isNotNull);
      expect((await tracksByLocator())['tomb-1']!.inLibrary, 0);

      await savedItems.undoUnsave(receipt!, 2200);
      expect((await tracksByLocator())['tomb-1']!.inLibrary, 1);
      await expectLibraryMembershipInvariant(db);
      await expectSavedItemInvariant(db);
    });

    test('BrowseTrackWriter methods can be overridden by fakes', () async {
      final fake = _FakeBrowseTrackWriter();
      final BrowseTrackWriter typed = fake;
      final saved = await typed.saveItem(
        accountUid,
        kind: SavedItemKind.album,
        remoteId: 'al-f',
        snapshot: _albumSnap,
        songs: [_song(accountUid, 'f-1')],
        complete: true,
        capped: false,
      );
      expect(saved.added, 1);
      expect(
        await typed.refreshSavedItem(
          accountUid,
          kind: SavedItemKind.album,
          remoteId: 'al-f',
          snapshot: _albumSnap,
          songs: [_song(accountUid, 'f-1')],
          complete: true,
          capped: false,
        ),
        isNotNull,
      );
      final pl = await typed.saveAsNewPlaylist(
        accountUid,
        name: 'Mix',
        songs: [_song(accountUid, 'f-1')],
      );
      expect(
        await typed.undoSaveAsNewPlaylist(pl.playlistUid, const []),
        isTrue,
      );
      expect(fake.saveCalls, 1);
      expect(fake.refreshCalls, 1);
      expect(fake.savePlaylistCalls, 1);
      expect(fake.undoPlaylistCalls, 1);
    });

    test('saveItem and refreshSavedItem roll back tracks and holds when saved_item_tracks insert aborts', () async {
      const triggerSql =
          'CREATE TRIGGER abort_saved_item_tracks '
          'BEFORE INSERT ON saved_item_tracks '
          "BEGIN SELECT RAISE(ABORT, 'abort saved_item_tracks'); END";
      await db.customStatement(triggerSql);

      final s1 = _song(accountUid, 'ab-1');
      final s2 = _song(accountUid, 'ab-2');

      await expectLater(
        () => writer.saveItem(
          accountUid,
          kind: SavedItemKind.album,
          remoteId: 'al-ab',
          snapshot: _albumSnap,
          songs: [s1],
          complete: true,
          capped: false,
        ),
        throwsA(anything),
      );
      expect(await db.select(db.tracks).get(), isEmpty);
      expect(await db.select(db.savedItems).get(), isEmpty);
      expect(await db.select(db.savedItemTracks).get(), isEmpty);

      // Drop trigger, seed saved album with s1, then re-arm trigger for refresh.
      await db.customStatement('DROP TRIGGER abort_saved_item_tracks');
      await writer.saveItem(
        accountUid,
        kind: SavedItemKind.album,
        remoteId: 'al-ab',
        snapshot: _albumSnap,
        songs: [s1],
        complete: true,
        capped: false,
      );
      await db.customStatement(triggerSql);

      clock += 50;
      await expectLater(
        () => writer.refreshSavedItem(
          accountUid,
          kind: SavedItemKind.album,
          remoteId: 'al-ab',
          snapshot: _albumSnap,
          songs: [s1, s2],
          complete: true,
          capped: false,
        ),
        throwsA(anything),
      );
      final rows = await tracksByLocator();
      expect(rows.keys, ['ab-1']);
      expect(await db.select(db.savedItemTracks).get(), hasLength(1));

      await db.customStatement('DROP TRIGGER abort_saved_item_tracks');
      await expectLibraryMembershipInvariant(db);
      await expectSavedItemInvariant(db);
    });

    test('refreshSavedItem respects mid-flight un-save via in-transaction re-check', () async {
      final s1 = _song(accountUid, 'race-1');
      final s2 = _song(accountUid, 'race-2');
      await writer.saveItem(
        accountUid,
        kind: SavedItemKind.album,
        remoteId: 'al-race',
        snapshot: _albumSnap,
        songs: [s1],
        complete: true,
        capped: false,
      );

      final ref = (
        sourceUid: accountUid,
        kind: SavedItemKind.album,
        remoteId: 'al-race',
      );
      var fired = false;
      Future<Unsave?>? unsaveFuture;
      final racingWriter = BrowseTrackWriter(
        db,
        traitsOf: testTraitsOf,
        now: () {
          if (!fired) {
            fired = true;
            unsaveFuture = savedItems.unsave(ref, clock + 10);
            unawaited(unsaveFuture);
          }
          return clock + 50;
        },
      );

      final result = await racingWriter.refreshSavedItem(
        accountUid,
        kind: SavedItemKind.album,
        remoteId: 'al-race',
        snapshot: _albumSnap,
        songs: [s1, s2],
        complete: true,
        capped: false,
      );
      await unsaveFuture;

      expect(fired, isTrue);
      expect(result, isNull);
      final rows = await tracksByLocator();
      expect(rows.keys, ['race-1']);
      expect(rows['race-1']!.inLibrary, 0);
      await expectLibraryMembershipInvariant(db);
      await expectSavedItemInvariant(db);
    });
  });

  group('BrowseTrackWriter saveAsNewPlaylist and undo', () {
    test('saveAsNewPlaylist tracks newly added songs and undo releases only unheld ones atomically', () async {
      final preExisting = _song(accountUid, 'pre-1');
      final favLater = _song(accountUid, 'fav-1');
      final otherPlLater = _song(accountUid, 'other-pl-1');
      final savedLater = _song(accountUid, 'saved-1');
      final plainNew = _song(accountUid, 'plain-1');

      await writer.addToLibrary(accountUid, [preExisting]);

      clock += 100;
      final saved = await writer.saveAsNewPlaylist(
        accountUid,
        name: 'My Cloud Mix',
        songs: [
          preExisting,
          favLater,
          favLater, // duplicate ignored
          otherPlLater,
          savedLater,
          plainNew,
        ],
      );

      expect(saved.trackCount, 5);
      final rows = await tracksByLocator();
      expect(
        saved.addedToLibrary,
        unorderedEquals([
          TrackId(rows['fav-1']!.id),
          TrackId(rows['other-pl-1']!.id),
          TrackId(rows['saved-1']!.id),
          TrackId(rows['plain-1']!.id),
        ]),
      );

      // User favorites favLater, adds otherPlLater to another playlist,
      // and saves an album holding savedLater before pressing Undo.
      await FavoritesRepository(db)
          .setFavorite([TrackId(rows['fav-1']!.id)], true);
      await PlaylistRepository(db, now: () => clock + 10).createPlaylist(
        name: 'Keepers',
        tracks: [TrackId(rows['other-pl-1']!.id)],
      );
      await writer.saveItem(
        accountUid,
        kind: SavedItemKind.album,
        remoteId: 'al-hold',
        snapshot: _albumSnap,
        songs: [savedLater],
        complete: true,
        capped: false,
      );

      clock += 50;
      final undone = await writer.undoSaveAsNewPlaylist(
        saved.playlistUid,
        saved.addedToLibrary,
      );
      expect(undone, isTrue);

      final after = await tracksByLocator();
      expect(after['pre-1']!.inLibrary, 1);
      expect(after['fav-1']!.inLibrary, 1);
      expect(after['other-pl-1']!.inLibrary, 1);
      expect(after['saved-1']!.inLibrary, 1);
      expect(after['plain-1']!.inLibrary, 0);
      await expectLibraryMembershipInvariant(db);
      await expectSavedItemInvariant(db);
    });

    test('undoSaveAsNewPlaylist returns false and touches no tracks when playlist is already deleted', () async {
      final s1 = _song(accountUid, 'gone-1');
      final saved = await writer.saveAsNewPlaylist(
        accountUid,
        name: 'Temp Mix',
        songs: [s1],
      );
      expect(saved.addedToLibrary, hasLength(1));

      // Delete playlist directly first.
      expect(
        await PlaylistRepository(db).deletePlaylist(saved.playlistUid),
        isTrue,
      );
      expect((await tracksByLocator())['gone-1']!.inLibrary, 1);

      // Undo sees playlist already gone -> returns false, leaves track in Library.
      final undone = await writer.undoSaveAsNewPlaylist(
        saved.playlistUid,
        saved.addedToLibrary,
      );
      expect(undone, isFalse);
      expect((await tracksByLocator())['gone-1']!.inLibrary, 1);
    });

    test(
      'saveAsNewPlaylist rolls back tracks when playlist name is invalid',
      () async {
        await expectLater(
          () => writer.saveAsNewPlaylist(
            accountUid,
            name: '   ',
            songs: [_song(accountUid, 'bad-name-1')],
          ),
          throwsArgumentError,
        );
        expect(await db.select(db.tracks).get(), isEmpty);
      },
    );

    test('undoSaveAsNewPlaylist rolls back playlist deletion when releasing tracks aborts', () async {
      final s1 = _song(accountUid, 'undo-ab-1');
      final saved = await writer.saveAsNewPlaylist(
        accountUid,
        name: 'Atomic Mix',
        songs: [s1],
      );
      expect(saved.addedToLibrary, hasLength(1));

      await db.customStatement(
        'CREATE TRIGGER abort_release_in_library '
        'BEFORE UPDATE OF in_library ON tracks '
        'WHEN new.in_library = 0 '
        "BEGIN SELECT RAISE(ABORT, 'abort release'); END",
      );

      await expectLater(
        () => writer.undoSaveAsNewPlaylist(
          saved.playlistUid,
          saved.addedToLibrary,
        ),
        throwsA(anything),
      );

      expect(
        await PlaylistRepository(db).loadPlaylist(saved.playlistUid),
        isNotNull,
      );
      expect((await tracksByLocator())['undo-ab-1']!.inLibrary, 1);

      await db.customStatement('DROP TRIGGER abort_release_in_library');
      await expectLibraryMembershipInvariant(db);
      await expectSavedItemInvariant(db);
    });

    test('refreshSavedItem relinks a uniquely matched cloud_gone Subsonic track on the same account preserving id, favorites and playlists', () async {
      final orig = _song(
        accountUid,
        'old-nav-id',
        title: '1 Phút',
        artist: 'Andiez',
        album: '1 Phút',
      );
      await writer.saveItem(
        accountUid,
        kind: SavedItemKind.album,
        remoteId: 'al-relink',
        snapshot: _albumSnap,
        songs: [orig],
        complete: true,
        capped: false,
      );
      final original = (await tracksByLocator())['old-nav-id']!;
      final origId = TrackId(original.id);

      await FavoritesRepository(db).setFavorite([origId], true);
      final plUid = await PlaylistRepository(
        db,
        now: () => clock + 10,
      ).createPlaylist(name: 'E2E Mine', tracks: [origId]);

      // Server moved the file out -> stream/refresh marked the old row cloud_gone.
      await (db.update(db.tracks)..where((t) => t.id.equals(original.id)))
          .write(const TracksCompanion(scanError: Value('cloud_gone')));

      // File restored on the same server under a new Subsonic id.
      final restored = _song(
        accountUid,
        'new-nav-id',
        title: '1 Phút',
        artist: 'Andiez',
        album: '1 Phút',
      );
      clock += 100;
      await writer.refreshSavedItem(
        accountUid,
        kind: SavedItemKind.album,
        remoteId: 'al-relink',
        snapshot: _albumSnap,
        songs: [restored],
        complete: true,
        capped: false,
      );

      final rows = await db.select(db.tracks).get();
      expect(rows, hasLength(1));
      final relinked = rows.single;
      expect(relinked.id, original.id);
      expect(relinked.uid, original.uid);
      expect(relinked.locator, 'new-nav-id');
      expect(relinked.scanError, isNull);
      expect(relinked.inLibrary, 1);

      final favDetail = await PlaylistRepository(db)
          .loadPlaylist(PlaylistUids.favorites);
      expect(favDetail!.entries.map((e) => e.info.id), [origId]);
      final plDetail = await PlaylistRepository(db).loadPlaylist(plUid);
      expect(plDetail!.entries.map((e) => e.info.id), [origId]);
      await expectLibraryMembershipInvariant(db);
      await expectSavedItemInvariant(db);
    });

    test('cloud_gone relinking never merges across accounts, skips ambiguous gone or incoming matches, and stays off ensureTrack', () async {
      final otherSourceId = await addSource(
        db,
        kind: SourceKind.subsonic,
        uid: 'sub-other',
        name: 'Gonic',
        root: 'http://192.168.1.10:4747',
      );
      await addMount(db, otherSourceId, root: 'http://192.168.1.10:4747');

      // 1. Insert a cloud_gone track on sub-other with identical metadata.
      final otherIds = await writer.ensureTrack('sub-other', [
        _song(
          'sub-other',
          'other-old',
          title: 'Bare',
          artist: 'Fixture',
          album: 'Bare',
        ),
      ]);
      await (db.update(db.tracks)
            ..where((t) => t.id.equals(otherIds.single.value)))
          .write(const TracksCompanion(scanError: Value('cloud_gone')));

      // Adding on accountUid must NOT touch sub-other's row.
      await writer.addToLibrary(accountUid, [
        _song(
          accountUid,
          'acc1-new',
          title: 'Bare',
          artist: 'Fixture',
          album: 'Bare',
        ),
      ]);
      final otherRow = await (db.select(
        db.tracks,
      )..where((t) => t.id.equals(otherIds.single.value))).getSingle();
      expect(otherRow.locator, 'other-old');
      expect(otherRow.scanError, 'cloud_gone');

      // 2. Two cloud_gone rows with identical metadata on accountUid -> ambiguous, do not relink.
      final dup1 = await writer.ensureTrack(accountUid, [
        _song(
          accountUid,
          'amb-1',
          title: 'Moon',
          artist: 'Fixture',
          album: 'Moon',
        ),
      ]);
      final dup2 = await writer.ensureTrack(accountUid, [
        _song(
          accountUid,
          'amb-2',
          title: 'Moon',
          artist: 'Fixture',
          album: 'Moon',
        ),
      ]);
      for (final id in [dup1.single, dup2.single]) {
        await (db.update(db.tracks)..where((t) => t.id.equals(id.value))).write(
          const TracksCompanion(scanError: Value('cloud_gone')),
        );
      }

      await writer.addToLibrary(accountUid, [
        _song(
          accountUid,
          'amb-new',
          title: 'Moon',
          artist: 'Fixture',
          album: 'Moon',
        ),
      ]);
      var rows = await tracksByLocator();
      expect(rows['amb-1']!.scanError, 'cloud_gone');
      expect(rows['amb-2']!.scanError, 'cloud_gone');
      expect(rows['amb-new']!.scanError, isNull);

      // 3. Two incoming items with identical metadata matching ONE cloud_gone
      //    row -> ambiguous incoming, neither may claim the gone row.
      final singleGone = await writer.ensureTrack(accountUid, [
        _song(
          accountUid,
          'dup-in-old',
          title: 'Twin',
          artist: 'Fixture',
          album: 'Twin',
        ),
      ]);
      await (db.update(db.tracks)
            ..where((t) => t.id.equals(singleGone.single.value)))
          .write(const TracksCompanion(scanError: Value('cloud_gone')));

      await writer.addToLibrary(accountUid, [
        _song(
          accountUid,
          'dup-in-new-1',
          title: 'Twin',
          artist: 'Fixture',
          album: 'Twin',
        ),
        _song(
          accountUid,
          'dup-in-new-2',
          title: 'Twin',
          artist: 'Fixture',
          album: 'Twin',
        ),
      ]);
      rows = await tracksByLocator();
      expect(rows['dup-in-old']!.scanError, 'cloud_gone');
      expect(rows['dup-in-new-1'], isNotNull);
      expect(rows['dup-in-new-2'], isNotNull);

      // 4. ensureTrack (playback start path) does not run optional relinking.
      final playGone = await writer.ensureTrack(accountUid, [
        _song(
          accountUid,
          'play-old',
          title: 'Fast Start',
          artist: 'Fixture',
          album: 'Fast Start',
        ),
      ]);
      await (db.update(db.tracks)
            ..where((t) => t.id.equals(playGone.single.value)))
          .write(const TracksCompanion(scanError: Value('cloud_gone')));
      final ensured = await writer.ensureTrack(accountUid, [
        _song(
          accountUid,
          'play-new',
          title: 'Fast Start',
          artist: 'Fixture',
          album: 'Fast Start',
        ),
      ]);
      expect(ensured.single, isNot(playGone.single));
      rows = await tracksByLocator();
      expect(rows['play-old']!.scanError, 'cloud_gone');
      expect(rows['play-new']!.scanError, isNull);
    });

    test('relinking invalidates changed or removed artwork, updates browse tags, and allows the next detail refresh to write tags', () async {
      final server = Server();
      final detailSong = <String, Object>{
        'id': 'new-id-1',
        'title': 'Restored',
        'artist': 'Artist',
        'album': 'Album',
        'year': 2025,
        'track': 7,
        'duration': 200,
        'bitRate': 320,
        'suffix': 'flac',
        'coverArt': 'new-art',
        'contributors': [
          {
            'role': 'composer',
            'artist': {'name': 'Detail Composer'},
          },
        ],
      };
      await server.start((r) {
        if (r.uri.path.endsWith('getCoverArt.view')) {
          r.response
            ..headers.set('content-type', 'image/png')
            ..add([137, 80, 78, 71]);
        } else {
          respond(r, data: {'song': detailSong});
        }
      });

      final coverImporter = _StubCoverImporter('fresh-art-key');
      final subCovers = SubsonicCoverImport(
        db,
        'unused',
        importer: coverImporter,
      );
      final relinkWriter = BrowseTrackWriter(
        db,
        traitsOf: testTraitsOf,
        covers: subCovers,
        providerFor: (uid) => uid == accountUid ? server.provider : null,
        now: () => clock,
      );

      final orig = _song(
        accountUid,
        'old-id-1',
        title: 'Restored',
        artist: 'Artist',
        album: 'Album',
        coverRef: 'old-art',
        year: 2020,
        trackNo: 1,
        genre: 'Pop',
        bitrate: 128,
        codec: 'mp3',
      );
      await relinkWriter.saveItem(
        accountUid,
        kind: SavedItemKind.album,
        remoteId: 'al-art',
        snapshot: _albumSnap,
        songs: [orig],
        complete: true,
        capped: false,
      );
      final origRow = (await tracksByLocator())['old-id-1']!;
      await (db.update(db.tracks)..where((t) => t.id.equals(origRow.id))).write(
        const TracksCompanion(
          scanError: Value('cloud_gone'),
          coverKey: Value('old-key'),
        ),
      );

      // Restore with new id, new artwork, and updated browse tags + revision.
      final restored = _song(
        accountUid,
        'new-id-1',
        title: 'Restored',
        artist: 'Artist',
        album: 'Album',
        coverRef: 'new-art',
        revision: 'browse-rev-1',
        year: 2025,
        trackNo: 7,
        genre: 'Jazz',
        bitrate: 320,
        codec: 'flac',
      );
      await relinkWriter.refreshSavedItem(
        accountUid,
        kind: SavedItemKind.album,
        remoteId: 'al-art',
        snapshot: _albumSnap,
        songs: [restored],
        complete: true,
        capped: false,
      );
      // Wait for background cover import to finish.
      for (var i = 0; i < 30 && coverImporter.calls == 0; i++) {
        await pumpEventQueue();
      }

      final afterRelink = await (db.select(
        db.tracks,
      )..where((t) => t.id.equals(origRow.id))).getSingle();
      expect(afterRelink.locator, 'new-id-1');
      expect(afterRelink.scanError, isNull);
      expect(afterRelink.year, 2025);
      expect(afterRelink.trackNo, 7);
      expect(afterRelink.genre, 'Jazz');
      expect(afterRelink.bitrate, 320);
      expect(afterRelink.codec, 'flac');
      expect(afterRelink.revision, isNull);
      expect(afterRelink.coverKey, 'fresh-art-key');
      final details = await (db.select(
        db.trackDetails,
      )..where((d) => d.trackId.equals(origRow.id))).getSingle();
      expect(details.coverSrc, 'new-art');

      // Next SubsonicSongRefresh does NOT skip writing detail-only tags.
      final refresher = SubsonicSongRefresh(
        db,
        traitsOf: testTraitsOf,
        providerFor: (uid) => uid == accountUid ? server.provider : null,
        reportAuthFailed: (_) async {},
        covers: subCovers,
      );
      await refresher.refresh(origRow.id);
      final afterRefresh = await (db.select(
        db.tracks,
      )..where((t) => t.id.equals(origRow.id))).getSingle();
      expect(afterRefresh.composer, 'Detail Composer');
      expect(afterRefresh.revision, isNotNull);

      // Relinking when artwork disappears must clear old cover_key and cover_src.
      await (db.update(db.tracks)..where((t) => t.id.equals(origRow.id))).write(
        const TracksCompanion(scanError: Value('cloud_gone')),
      );
      await relinkWriter.refreshSavedItem(
        accountUid,
        kind: SavedItemKind.album,
        remoteId: 'al-art',
        snapshot: _albumSnap,
        songs: [
          _song(
            accountUid,
            'new-id-2',
            title: 'Restored',
            artist: 'Artist',
            album: 'Album',
            coverRef: null,
          ),
        ],
        complete: true,
        capped: false,
      );
      final afterNoArt = await (db.select(
        db.tracks,
      )..where((t) => t.id.equals(origRow.id))).getSingle();
      expect(afterNoArt.locator, 'new-id-2');
      expect(afterNoArt.coverKey, isNull);
      final noArtDetails = await (db.select(
        db.trackDetails,
      )..where((d) => d.trackId.equals(origRow.id))).getSingle();
      expect(noArtDetails.coverSrc, isNull);
    });

    test('relinking clears old ReplayGain when replacement has none and preserves other extra_tags keys', () async {
      // 1. Track with gain -> cloud_gone -> relink to replacement without gain.
      await writer.saveItem(
        accountUid,
        kind: SavedItemKind.album,
        remoteId: 'al-rg',
        snapshot: _albumSnap,
        songs: [
          _song(
            accountUid,
            'rg-old-1',
            title: 'Loud Track',
            artist: 'Artist',
            album: 'Album',
            rgTrackGain: -8.0,
            rgAlbumGain: -7.5,
          ),
        ],
        complete: true,
        capped: false,
      );
      final row = (await tracksByLocator())['rg-old-1']!;
      final initialDetails = await (db.select(
        db.trackDetails,
      )..where((d) => d.trackId.equals(row.id))).getSingle();
      expect(decodeExtraTags(initialDetails.extraTags).rgTrackGain, -8.0);

      await (db.update(db.tracks)..where((t) => t.id.equals(row.id))).write(
        const TracksCompanion(scanError: Value('cloud_gone')),
      );
      await writer.refreshSavedItem(
        accountUid,
        kind: SavedItemKind.album,
        remoteId: 'al-rg',
        snapshot: _albumSnap,
        songs: [
          _song(
            accountUid,
            'rg-new-1',
            title: 'Loud Track',
            artist: 'Artist',
            album: 'Album',
          ),
        ],
        complete: true,
        capped: false,
      );
      final clearedDetails = await (db.select(
        db.trackDetails,
      )..where((d) => d.trackId.equals(row.id))).getSingle();
      expect(clearedDetails.extraTags, isNull);

      // 2. Track with description + gain -> relink updates gain and clears gain
      //    while keeping description intact.
      await upsertTrackDetails(
        db,
        TrackDetailsCompanion(
          trackId: Value(row.id),
          extraTags: Value(
            encodeExtraTags(description: 'Keep note', rgTrackGain: -8.0),
          ),
        ),
      );
      await (db.update(db.tracks)..where((t) => t.id.equals(row.id))).write(
        const TracksCompanion(scanError: Value('cloud_gone')),
      );
      await writer.refreshSavedItem(
        accountUid,
        kind: SavedItemKind.album,
        remoteId: 'al-rg',
        snapshot: _albumSnap,
        songs: [
          _song(
            accountUid,
            'rg-new-2',
            title: 'Loud Track',
            artist: 'Artist',
            album: 'Album',
            rgTrackGain: -5.5,
          ),
        ],
        complete: true,
        capped: false,
      );
      var details = await (db.select(
        db.trackDetails,
      )..where((d) => d.trackId.equals(row.id))).getSingle();
      var decoded = decodeExtraTags(details.extraTags);
      expect(decoded.description, 'Keep note');
      expect(decoded.rgTrackGain, -5.5);
      expect(decoded.rgTrackKind, ReplayGainKind.rg);

      await (db.update(db.tracks)..where((t) => t.id.equals(row.id))).write(
        const TracksCompanion(scanError: Value('cloud_gone')),
      );
      await writer.refreshSavedItem(
        accountUid,
        kind: SavedItemKind.album,
        remoteId: 'al-rg',
        snapshot: _albumSnap,
        songs: [
          _song(
            accountUid,
            'rg-new-3',
            title: 'Loud Track',
            artist: 'Artist',
            album: 'Album',
          ),
        ],
        complete: true,
        capped: false,
      );
      details = await (db.select(
        db.trackDetails,
      )..where((d) => d.trackId.equals(row.id))).getSingle();
      decoded = decodeExtraTags(details.extraTags);
      expect(decoded.description, 'Keep note');
      expect(decoded.rgTrackGain, isNull);
      expect(decoded.rgAlbumGain, isNull);
    });
  });
}

class _StubCoverImporter implements CoverImporter {
  _StubCoverImporter(this.key);
  final String key;
  int calls = 0;

  @override
  Future<CoverImportResult> import({
    required String path,
    required String outDir,
    Object? crop,
  }) async {
    calls++;
    return CoverImportResult.done(key: key);
  }
}
