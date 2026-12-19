import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/row_uids.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/library/data/membership/saved_item_store.dart';
import 'package:hilody/src/library/domain/membership/saved_items.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/plugins/data/store/plugin_config_store.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';

import '../../database/support/test_db.dart';
import '../../library/ui/membership/membership_invariant.dart';
import '../../plugins/data/store_test_support.dart';
import 'tracks_test_support.dart';

class _RacingConfig extends PluginConfigStore {
  _RacingConfig(super.db, super.rows);

  Future<void> Function()? before;

  @override
  Future<PluginConfigData> read(String installId) async {
    final run = before;
    before = null;
    await run?.call();
    return super.read(installId);
  }
}

const _snap = SavedItemSnapshot(
  title: 'Night Visions',
  artistLine: 'Imagine Dragons',
  year: 2012,
  trackCount: 2,
  capped: false,
);

void main() {
  late AppDatabase db;
  late PluginRows rows;
  late _RacingConfig config;
  late OnlineTrackWriter writer;
  late SavedItemStore savedItems;
  var clock = 1000;
  final id = testInstallId();

  setUp(() async {
    clock = 1000;
    db = openTestDb();
    rows = PluginRows(db, clock: () => clock);
    config = _RacingConfig(db, rows);
    savedItems = SavedItemStore(db);
    writer = OnlineTrackWriter(
      db,
      rows,
      config,
      storageOf(db),
      now: () => clock,
    );
  });
  tearDown(() => db.close());

  test(
    'saveItem filters non-track and repeated cards, saves tracks into Library',
    () async {
      final pluginRow = await installStreaming(rows);
      final sourceUid = sourceUidForRemote(
        SourceKind.plugin,
        pluginSourceAccount(pluginRow),
        id,
      );

      final result = await writer.saveItem(
        id,
        kind: SavedItemKind.album,
        remoteId: 'alb-1',
        snapshot: _snap,
        cards: [
          track('alb-card', kind: OnlineCardKind.album, title: 'Album Card'),
          track('art-card', kind: OnlineCardKind.artist, title: 'Artist Card'),
          track('t1', title: 'Radioactive', artist: 'Imagine Dragons'),
          track('t1', title: 'Radioactive Duplicate', artist: 'Other'),
          track('t2', title: 'Demons', artist: 'Imagine Dragons'),
        ],
        complete: true,
        capped: false,
      );
      await expectSavedItemInvariant(db);

      expect(result, (added: 2, already: 0, capped: false));
      final tracks = await db.select(db.tracks).get();
      expect(
        tracks.map((t) => (t.locator, t.title, t.inLibrary)),
        unorderedEquals([('t1', 'Radioactive', 1), ('t2', 'Demons', 1)]),
      );
      expect(
        await savedItems.savedRemoteIds(sourceUid, SavedItemKind.album, [
          'alb-1',
        ]),
        {'alb-1'},
      );
    },
  );

  test(
    'saveItem rejects empty, non-track-only, over-cap, or invalid kind',
    () async {
      await installStreaming(rows);
      await expectLater(
        writer.saveItem(
          id,
          kind: SavedItemKind.album,
          remoteId: 'alb-empty',
          snapshot: _snap,
          cards: [track('a', kind: OnlineCardKind.album)],
          complete: true,
          capped: false,
        ),
        throwsArgumentError,
      );
      await expectLater(
        writer.saveItem(
          id,
          kind: SavedItemKind.artist,
          remoteId: 'art-1',
          snapshot: _snap,
          cards: [track('t1')],
          complete: true,
          capped: false,
        ),
        throwsArgumentError,
      );
      await expectLater(
        writer.saveItem(
          id,
          kind: SavedItemKind.playlistRemote,
          remoteId: 'pl-big',
          snapshot: _snap,
          cards: [for (var i = 0; i < 1001; i++) track('t$i')],
          complete: false,
          capped: true,
        ),
        throwsArgumentError,
      );
      expect(await db.select(db.tracks).get(), isEmpty);
      expect(await db.select(db.savedItems).get(), isEmpty);
    },
  );

  test('refreshSavedItem when unsaved leaves tracks table unchanged', () async {
    await installStreaming(rows);
    final res = await writer.refreshSavedItem(
      id,
      kind: SavedItemKind.album,
      remoteId: 'unsaved-alb',
      snapshot: _snap,
      cards: [track('t1'), track('t2')],
      complete: true,
      capped: false,
    );
    expect(res, isNull);
    expect(await db.select(db.tracks).get(), isEmpty);
    expect(await db.select(db.savedItems).get(), isEmpty);

    // Empty / non-track-only refresh is also a no-op.
    expect(
      await writer.refreshSavedItem(
        id,
        kind: SavedItemKind.album,
        remoteId: 'unsaved-alb',
        snapshot: _snap,
        cards: [track('x', kind: OnlineCardKind.artist)],
        complete: true,
        capped: false,
      ),
      isNull,
    );
  });

  test('refreshSavedItem when saved adds new tracks and skips writing if unsaved mid-flight', () async {
    final pluginRow = await installStreaming(rows);
    final sourceUid = sourceUidForRemote(
      SourceKind.plugin,
      pluginSourceAccount(pluginRow),
      id,
    );
    final ref = (
      sourceUid: sourceUid,
      kind: SavedItemKind.playlistRemote,
      remoteId: 'pl-1',
    );

    await writer.saveItem(
      id,
      kind: ref.kind,
      remoteId: ref.remoteId,
      snapshot: _snap,
      cards: [track('t1')],
      complete: false,
      capped: false,
    );
    await expectSavedItemInvariant(db);

    clock = 2000;
    final refreshed = await writer.refreshSavedItem(
      id,
      kind: ref.kind,
      remoteId: ref.remoteId,
      snapshot: _snap,
      cards: [track('t1'), track('t2')],
      complete: true,
      capped: false,
    );
    await expectSavedItemInvariant(db);
    expect(refreshed, (added: 1, already: 1, capped: false));
    expect(
      (await db.select(db.tracks).get()).map((t) => t.locator),
      unorderedEquals(['t1', 't2']),
    );

    // Simulate un-save racing between pre-check and transaction start:
    // no new track row ('t3') may be written.
    config.before = () async {
      await savedItems.unsave(ref, 2500);
    };
    clock = 3000;
    final raced = await writer.refreshSavedItem(
      id,
      kind: ref.kind,
      remoteId: ref.remoteId,
      snapshot: _snap,
      cards: [track('t1'), track('t2'), track('t3')],
      complete: true,
      capped: false,
    );
    await expectSavedItemInvariant(db);
    expect(raced, isNull);
    expect(
      (await db.select(db.tracks).get()).map((t) => t.locator),
      unorderedEquals(['t1', 't2']),
    );
  });

  test('plugin changed mid-write refuses saveItem and keeps nothing', () async {
    await installStreaming(rows);
    config.before = () async {
      await rows.remove(id);
    };

    await expectLater(
      writer.saveItem(
        id,
        kind: SavedItemKind.album,
        remoteId: 'alb-race',
        snapshot: _snap,
        cards: [track('t1'), track('t2')],
        complete: true,
        capped: false,
      ),
      throwsA(isA<OnlineWriteRefused>()),
    );
    expect(await db.select(db.tracks).get(), isEmpty);
    expect(await db.select(db.savedItems).get(), isEmpty);
    expect(await db.select(db.savedItemTracks).get(), isEmpty);
  });
}
