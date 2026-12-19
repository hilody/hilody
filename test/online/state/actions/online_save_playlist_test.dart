import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/library/data/favorites_repository.dart';
import 'package:hilody/src/library/data/playlists/playlist_repository.dart';
import 'package:hilody/src/library/domain/membership/saved_items.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/state/actions/online_save_playlist.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';

import '../../../database/support/test_db.dart';
import '../../../library/ui/membership/membership_invariant.dart';
import '../../../plugins/data/store_test_support.dart';
import '../../tracks/tracks_test_support.dart';
import '../detail/detail_support.dart' show albumCard, song;

class _Writer implements OnlineTrackWriter {
  final saved = <({String name, List<String> ids})>[];
  final undone = <({String uid, List<TrackId> added})>[];
  Object? failWith;
  bool failUndo = false;
  List<TrackId> nextAdded = const [];

  @override
  Future<SavedOnlinePlaylist> saveAsNewPlaylist(
    String installId, {
    required String name,
    required List<OnlineCard> cards,
  }) async {
    if (failWith != null) throw failWith!;
    saved.add((name: name, ids: [for (final c in cards) c.id]));
    return SavedOnlinePlaylist(
      playlistUid: 'uid-1',
      trackCount: cards.length,
      addedToLibrary: nextAdded,
    );
  }

  @override
  Future<bool> undoSaveAsNewPlaylist(
    String playlistUid,
    Iterable<TrackId> addedToLibrary,
  ) async {
    if (failUndo) throw StateError('boom');
    undone.add((uid: playlistUid, added: addedToLibrary.toList()));
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Writer writer;
  late OnlineSavePlaylist save;

  setUp(() {
    writer = _Writer();
    save = OnlineSavePlaylist(writer);
  });

  Future<SavePlaylistResult> run(String title, List<OnlineCard> cards) => save
      .save('i', title: title, fallbackName: 'Album · Audius', cards: cards);

  test('saves the tracks once each under the cleaned name', () async {
    writer.nextAdded = const [TrackId(10), TrackId(20)];
    final result = await run('  After\u0007 Hours ', [
      song('a'),
      song('b'),
      song('a'),
      albumCard('x'),
    ]);
    final ok = result as PlaylistSaved;
    expect(ok.name, 'After Hours');
    expect(ok.count, 2);
    expect(ok.addedToLibrary, const [TrackId(10), TrackId(20)]);
    expect(writer.saved.single.ids, ['a', 'b']);
  });

  test('an empty name falls back to "<kind> · <source>"', () async {
    final result = await run(' \u0001 ', [song('a')]);
    expect((result as PlaylistSaved).name, 'Album · Audius');
  });

  test('a long name is cut to the playlist limit', () async {
    final result = await run('x' * 500, [song('a')]);
    expect((result as PlaylistSaved).name.length, 200);
  });

  test('at most 1000 tracks are written', () async {
    await run('t', [for (var i = 0; i < 1200; i++) song('t$i')]);
    expect(writer.saved.single.ids, hasLength(1000));
  });

  test('no track writes nothing', () async {
    expect(await run('t', [albumCard('x')]), isA<PlaylistNotSaved>());
    expect(writer.saved, isEmpty);
  });

  test('a refused or failed write is not saved and does not throw', () async {
    writer.failWith = const OnlineWriteRefused('gone');
    expect(await run('t', [song('a')]), isA<PlaylistNotSaved>());
    writer.failWith = StateError('db');
    expect(await run('t', [song('a')]), isA<PlaylistNotSaved>());
  });

  test('undo forwards saved result to writer; a failure surfaces', () async {
    const saved = PlaylistSaved(
      uid: 'uid-1',
      name: 'After Hours',
      count: 2,
      addedToLibrary: [TrackId(7)],
    );
    await save.undo(saved);
    expect(writer.undone, hasLength(1));
    expect(writer.undone.single.uid, 'uid-1');
    expect(writer.undone.single.added, const [TrackId(7)]);
    writer.failUndo = true;
    await expectLater(save.undo(saved), throwsStateError);
  });

  group('undo with real database', () {
    late AppDatabase db;
    late OnlineTrackWriter realWriter;
    late OnlineSavePlaylist action;
    late String installId;
    var clock = 1000;

    setUp(() async {
      clock = 1000;
      db = openTestDb();
      final rows = PluginRows(db, clock: () => clock);
      installId = testInstallId();
      await installStreaming(rows, installId: installId);
      realWriter = OnlineTrackWriter(
        db,
        rows,
        configOf(db, rows),
        storageOf(db),
        now: () => clock,
      );
      action = OnlineSavePlaylist(realWriter);
    });

    tearDown(() => db.close());

    Future<Map<String, int>> libraryFlags() async {
      final rows = await db.select(db.tracks).get();
      return {for (final r in rows) r.locator: r.inLibrary};
    }

    Future<TrackId> idOf(String locator) async => TrackId(
      (await (db.select(
        db.tracks,
      )..where((t) => t.locator.equals(locator))).getSingle()).id,
    );

    test('undo releases only newly added tracks, keeping pre-existing, favorited, playlist-held, and saved-item-held songs', () async {
      // Pre-existing song already in the Library before save.
      await realWriter.addToLibrary(installId, [track('pre')]);
      clock = 2000;

      final result = await action.save(
        installId,
        title: 'After Hours',
        fallbackName: 'Album · Audius',
        cards: [
          track('pre'),
          track('new-only'),
          track('new-fav'),
          track('new-pl'),
          track('new-saved'),
        ],
      );
      final saved = result as PlaylistSaved;
      await expectLibraryMembershipInvariant(db);
      await expectSavedItemInvariant(db);
      expect(saved.count, 5);
      expect(saved.addedToLibrary, hasLength(4));
      expect(await libraryFlags(), {
        'pre': 1,
        'new-only': 1,
        'new-fav': 1,
        'new-pl': 1,
        'new-saved': 1,
      });

      // After save: user favorites `new-fav`, puts `new-pl` in another
      // playlist, and saves an album containing `new-saved`.
      clock = 2500;
      await FavoritesRepository(
        db,
        now: () => clock,
      ).setFavorite([await idOf('new-fav')], true);
      await PlaylistRepository(
        db,
        now: () => clock,
      ).createPlaylist(name: 'Other', tracks: [await idOf('new-pl')]);
      await realWriter.saveItem(
        installId,
        kind: SavedItemKind.album,
        remoteId: 'alb-hold',
        snapshot: const SavedItemSnapshot(
          title: 'Hold',
          artistLine: 'Artist',
          trackCount: 1,
          capped: false,
        ),
        cards: [track('new-saved')],
        complete: true,
        capped: false,
      );
      await expectLibraryMembershipInvariant(db);
      await expectSavedItemInvariant(db);

      clock = 3000;
      expect(await action.undo(saved), isTrue);
      await expectLibraryMembershipInvariant(db);
      await expectSavedItemInvariant(db);
      expect(await PlaylistRepository(db).loadPlaylist(saved.uid), isNull);
      expect(await libraryFlags(), {
        'pre': 1,
        'new-only': 0,
        'new-fav': 1,
        'new-pl': 1,
        'new-saved': 1,
      });
    });

    test('undo when the playlist is already deleted returns false and releases nothing', () async {
      final result = await action.save(
        installId,
        title: 'Gone',
        fallbackName: 'Album · Audius',
        cards: [track('a'), track('b')],
      );
      final saved = result as PlaylistSaved;
      expect(saved.addedToLibrary, hasLength(2));

      // Playlist deleted separately before Undo fires.
      expect(await PlaylistRepository(db).deletePlaylist(saved.uid), isTrue);
      expect(await libraryFlags(), {'a': 1, 'b': 1});

      expect(await action.undo(saved), isFalse);
      await expectLibraryMembershipInvariant(db);
      await expectSavedItemInvariant(db);
      expect(await libraryFlags(), {'a': 1, 'b': 1});
    });

    test(
      'undo rolls back playlist deletion if releasing tracks fails',
      () async {
        final result = await action.save(
          installId,
          title: 'Atomic',
          fallbackName: 'Album · Audius',
          cards: [track('a'), track('b')],
        );
        final saved = result as PlaylistSaved;
        await expectLibraryMembershipInvariant(db);
        await expectSavedItemInvariant(db);
        expect(saved.addedToLibrary, hasLength(2));

        await db.customStatement(
          'CREATE TRIGGER abort_release BEFORE UPDATE OF in_library ON tracks '
          'WHEN new.in_library = 0 '
          "BEGIN SELECT RAISE(ABORT, 'forced release failure'); END",
        );
        await expectLater(action.undo(saved), throwsA(anything));
        await db.customStatement('DROP TRIGGER abort_release');

        // Single transaction: playlist and its entries must still exist.
        expect(await PlaylistRepository(db).loadPlaylist(saved.uid), isNotNull);
        expect(await db.select(db.playlistEntries).get(), hasLength(2));
        expect(await libraryFlags(), {'a': 1, 'b': 1});
        await expectLibraryMembershipInvariant(db);
        await expectSavedItemInvariant(db);

        // Once the trigger is gone, undo succeeds cleanly.
        expect(await action.undo(saved), isTrue);
        expect(await PlaylistRepository(db).loadPlaylist(saved.uid), isNull);
        expect(await libraryFlags(), {'a': 0, 'b': 0});
        await expectLibraryMembershipInvariant(db);
        await expectSavedItemInvariant(db);
      },
    );
  });
}
