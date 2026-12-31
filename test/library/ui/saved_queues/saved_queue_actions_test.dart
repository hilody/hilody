import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:hilody/src/library/domain/playlists/playlist_models.dart';
import 'package:hilody/src/library/domain/playlists/playlist_ids.dart';
import 'package:hilody/src/library/state/playlists/playlist_providers.dart';
import 'package:hilody/src/library/ui/saved_queues/saved_queue_menu.dart';
import 'package:hilody/src/library/ui/saved_queues/saved_queue_tile.dart';
import 'package:hilody/src/media/domain/play_context.dart';

import '../../../support/fake_playback_commands.dart';
import '../../../support/icon_button_finders.dart';
import '../menus/favorite_store_fake.dart';
import '../menus/menu_pump.dart';
import 'support/fake_saved_queue_store.dart';
import 'support/saved_queue_harness.dart';

final _saved = DateTime(2026, 11, 21, 21, 17).millisecondsSinceEpoch;

PlaylistDetail _q({
  String uid = 'a',
  List<int> ids = const [1, 2, 3, 4],
  Set<int> missing = const {},
  Set<int> remote = const {},
}) => savedQueue(
  uid,
  savedAt: _saved,
  ids: ids,
  missing: missing,
  remote: remote,
  kind: 'playlist',
  ref: 'pl1',
  label: 'Chạy bộ',
);

/// The list page with the menu of its only queue open.
Future<SavedQueueHarness> _openMenu(
  WidgetTester t, {
  PlaylistDetail? queue,
  FakeSavedQueueStore? store,
  FakePlaybackCommands? playback,
  double width = 400,
  bool onPage = false,
  List<Override> overrides = const [],
}) async {
  final s = store ?? FakeSavedQueueStore([queue ?? _q()]);
  final uid = s.queues.first.summary.uid;
  final h = await pumpSavedQueues(
    t,
    store: s,
    playback: playback,
    width: width,
    start: onPage ? '/playlists/queues/$uid' : '/playlists/queues',
    overrides: overrides,
  );
  await t.tap(byIconButton(l10nOf(t).libraryMenuMore).first);
  await pumpMenu(t);
  return h;
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('vi');
  });

  group('play', () {
    testWidgets('Play: present songs in order, saved source, moved up, toast', (
      t,
    ) async {
      final playback = FakePlaybackCommands();
      final h = await _openMenu(
        t,
        queue: _q(missing: {2}),
        playback: playback,
      );
      await t.tap(byMenuAction(l10nOf(t).savedQueueMenuPlay));
      await settle(t);
      final call = playback.calls.single as PlayTracksCall;
      expect(call.tracks.map((i) => i.value), [1, 3, 4]);
      expect(call.shuffle, isFalse);
      expect(
        call.context,
        const PlayContext(
          PlayContextKind.playlist,
          ref: 'pl1',
          label: 'Chạy bộ',
        ),
      );
      expect(h.store.touched, ['a']);
      expect(find.textContaining('Đang phát hàng đợi'), findsOneWidget);
    });

    testWidgets('a list the player refuses is not announced as playing', (
      t,
    ) async {
      final playback = FakePlaybackCommands()..playAccepted = false;
      final h = await _openMenu(
        t,
        queue: _q(remote: {1, 2, 3, 4}),
        playback: playback,
      );
      await t.tap(byMenuAction(l10nOf(t).savedQueueMenuPlay));
      await settle(t);
      expect(playback.calls, hasLength(1));
      expect(find.textContaining('Đang phát hàng đợi'), findsNothing);
      expect(h.store.touched, ['a'], reason: 'moved up all the same');
    });

    testWidgets('Play includes the online songs', (t) async {
      final playback = FakePlaybackCommands();
      await _openMenu(
        t,
        queue: _q(missing: {2}, remote: {3}),
        playback: playback,
      );
      await t.tap(byMenuAction(l10nOf(t).savedQueueMenuPlay));
      await settle(t);
      final call = playback.calls.single as PlayTracksCall;
      expect(call.tracks.map((i) => i.value), [1, 3, 4]);
    });

    testWidgets('Shuffle plays shuffled', (t) async {
      final playback = FakePlaybackCommands();
      await _openMenu(t, playback: playback);
      await t.tap(find.text(l10nOf(t).libraryShuffle));
      await settle(t);
      expect((playback.calls.single as PlayTracksCall).shuffle, isTrue);
    });

    testWidgets('nothing can play by the time it is chosen: toast, no play', (
      t,
    ) async {
      final playback = FakePlaybackCommands();
      final store = FakeSavedQueueStore([_q()]);
      await _openMenu(t, store: store, playback: playback);
      // Every song went missing while the menu was open.
      store.set([
        _q(missing: {1, 2, 3, 4}),
      ]);
      await settle(t);
      await t.tap(byMenuAction(l10nOf(t).savedQueueMenuPlay));
      await settle(t);
      expect(find.text(l10nOf(t).libraryNothingToPlay), findsOneWidget);
      expect(playback.calls, isEmpty);
      expect(store.touched, isEmpty);
    });

    testWidgets('the queue is gone by the time it is chosen: toast', (t) async {
      final playback = FakePlaybackCommands();
      final store = FakeSavedQueueStore([_q()]);
      await _openMenu(t, store: store, playback: playback);
      store.set(const []);
      await settle(t);
      await t.tap(byMenuAction(l10nOf(t).savedQueueMenuPlay));
      await settle(t);
      expect(find.text(l10nOf(t).savedQueueNotFoundTitle), findsWidgets);
      expect(playback.calls, isEmpty);
    });
  });

  group('queue and playlists', () {
    testWidgets('Append reads the queue again when tapped', (t) async {
      final playback = FakePlaybackCommands();
      final store = FakeSavedQueueStore([_q()]);
      await _openMenu(t, store: store, playback: playback);
      store.set([
        _q(ids: [4, 2]),
      ]);
      await t.tap(byMenuAction(l10nOf(t).savedQueueMenuAppend));
      await settle(t);
      expect(
        (playback.calls.single as EnqueueCall).tracks.map((i) => i.value),
        [4, 2],
      );
    });
    testWidgets(
      'Playlist rechecks a vanished queue before opening the picker',
      (t) async {
        final store = FakeSavedQueueStore([_q()]);
        await _openMenu(t, store: store);
        store.set([]);
        await t.tap(byMenuAction(l10nOf(t).savedQueueMenuSaveAsPlaylist));
        await settle(t);
        expect(find.text(l10nOf(t).playlistPickerTitle), findsNothing);
        expect(find.text(l10nOf(t).savedQueueNotFoundTitle), findsOneWidget);
      },
    );

    testWidgets('Add to the end of the queue enqueues the present songs', (
      t,
    ) async {
      final playback = FakePlaybackCommands();
      await _openMenu(
        t,
        queue: _q(missing: {4}),
        playback: playback,
      );
      await t.tap(byMenuAction(l10nOf(t).savedQueueMenuAppend));
      await settle(t);
      final call = playback.calls.single as EnqueueCall;
      expect(call.tracks.map((i) => i.value), [1, 2, 3]);
      expect(find.text(l10nOf(t).libraryMenuQueued), findsOneWidget);
    });

    testWidgets('Add to the end of the queue includes the online songs', (
      t,
    ) async {
      final playback = FakePlaybackCommands();
      await _openMenu(
        t,
        queue: _q(missing: {4}, remote: {1}),
        playback: playback,
      );
      await t.tap(byMenuAction(l10nOf(t).savedQueueMenuAppend));
      await settle(t);
      final call = playback.calls.single as EnqueueCall;
      expect(call.tracks.map((i) => i.value), [1, 2, 3]);
    });

    testWidgets('Save as playlist opens the picker', (t) async {
      await _openMenu(t);
      await t.tap(byMenuAction(l10nOf(t).savedQueueMenuSaveAsPlaylist));
      await settle(t);
      expect(find.text(l10nOf(t).playlistPickerTitle), findsOneWidget);
    });
  });

  group('favorites', () {
    testWidgets('already favorited songs keep an add-only heart', (t) async {
      final store = FavoriteStoreFake(skipped: 2);
      final ids = {TrackId(1), TrackId(2)};
      await _openMenu(
        t,
        queue: _q(ids: [1, 2]),
        overrides: [
          playlistStoreProvider.overrideWithValue(store),
          favoriteTrackIdsProvider.overrideWith((_) => Stream.value(ids)),
        ],
      );

      final words = l10nOf(t);
      final heart = bySheetIconButton(words.libraryMenuFavoriteAll);
      expect(heart, findsOneWidget);
      expect(
        bySheetIconButton(words.libraryMenuBarUnfavoriteAll),
        findsNothing,
      );
      await t.tap(heart);
      await pumpMenu(t);
      expect(store.tracks.single, orderedEquals(ids));
      expect(store.targets.single, [PlaylistUids.favorites]);
      expect(heart, findsNothing);
    });
    testWidgets('adds the present songs in one write and says how many', (
      t,
    ) async {
      final favorites = FavoriteStoreFake(added: 1, skipped: 1);
      await _openMenu(
        t,
        queue: _q(ids: [1, 2, 2, 3], missing: {3}),
        overrides: [playlistStoreProvider.overrideWithValue(favorites)],
      );
      await t.tap(bySheetIconButton(l10nOf(t).libraryMenuFavoriteAll));
      await pumpMenu(t);
      expect(favorites.tracks.single.map((i) => i.value), [1, 2, 2]);
      expect(favorites.targets.single, [PlaylistUids.favorites]);
      expect(find.text(l10nOf(t).playlistFavoritedAll(1, 1)), findsOneWidget);
    });

    testWidgets('the queue is gone by then: its own toast, nothing written', (
      t,
    ) async {
      final favorites = FavoriteStoreFake();
      final store = FakeSavedQueueStore([_q()]);
      await _openMenu(
        t,
        store: store,
        overrides: [playlistStoreProvider.overrideWithValue(favorites)],
      );
      store.set(const []);
      await settle(t);
      await t.tap(bySheetIconButton(l10nOf(t).libraryMenuFavoriteAll));
      await pumpMenu(t);
      expect(find.text(l10nOf(t).savedQueueNotFoundTitle), findsOneWidget);
      expect(favorites.tracks, isEmpty);
    });

    testWidgets('a failure is a toast', (t) async {
      final favorites = FavoriteStoreFake()..error = StateError('no');
      await _openMenu(
        t,
        overrides: [playlistStoreProvider.overrideWithValue(favorites)],
      );
      await t.tap(bySheetIconButton(l10nOf(t).libraryMenuFavoriteAll));
      await pumpMenu(t);
      expect(find.text(l10nOf(t).libraryFavoriteFailed), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });

  group('remove missing', () {
    testWidgets('reads what is missing when chosen, not when the menu opened', (
      t,
    ) async {
      final store = FakeSavedQueueStore([
        _q(missing: {1, 2}),
      ]);
      await _openMenu(t, store: store);
      // One of them came back before the tap: the menu said two.
      store.set([
        _q(missing: {1}),
      ]);
      await settle(t);
      await tapMenuRow(t, find.text(l10nOf(t).savedQueueMenuRemoveMissing));
      await settle(t);
      expect(store.prunedMissing, ['a']);
      expect(find.text(l10nOf(t).savedQueueRemovedMissing(1)), findsOneWidget);
    });

    testWidgets('a failure is a toast', (t) async {
      final store = FakeSavedQueueStore([
        _q(missing: {1}),
      ]);
      await _openMenu(t, store: store);
      store.failWrites = true;
      await tapMenuRow(t, find.text(l10nOf(t).savedQueueMenuRemoveMissing));
      await settle(t);
      expect(find.text(l10nOf(t).savedQueueRemoveFailed), findsOneWidget);
    });
  });

  group('delete', () {
    testWidgets('Cancel keeps the queue and the menu closes', (t) async {
      final h = await _openMenu(t);
      await tapMenuRow(t, find.text(l10nOf(t).savedQueueMenuDelete));
      await settle(t);
      expect(find.text(l10nOf(t).savedQueueDeleteTitle), findsOneWidget);
      expect(find.text(l10nOf(t).savedQueueDeleteBody), findsOneWidget);
      await t.tap(find.text('Huỷ'));
      await settle(t);
      expect(h.store.deleted, isEmpty);
      expect(find.byType(SavedQueueTile), findsOneWidget);
    });

    testWidgets('from the list: deletes and says so', (t) async {
      final h = await _openMenu(t);
      await tapMenuRow(t, find.text(l10nOf(t).savedQueueMenuDelete));
      await settle(t);
      await t.tap(find.text(l10nOf(t).playlistDeleteConfirm));
      await settle(t);
      expect(h.store.deleted, ['a']);
      expect(find.byType(SavedQueueTile), findsNothing);
      expect(find.text(l10nOf(t).savedQueueDeleted), findsOneWidget);
    });

    testWidgets('on its own page: back to the list first, then delete', (
      t,
    ) async {
      final store = FakeSavedQueueStore([_q()]);
      // Opened from the list so the page has somewhere to pop to.
      final h = await pumpSavedQueues(t, store: store);
      await t.tap(find.byType(SavedQueueTile));
      await settle(t);
      expect(h.location, '/playlists/queues/a');
      String? whereWhenDeleted;
      store.beforeDelete = () => whereWhenDeleted = h.location;
      await t.tap(byIconButton(l10nOf(t).libraryMenuMore).first);
      await pumpMenu(t);
      await tapMenuRow(t, find.text(l10nOf(t).savedQueueMenuDelete));
      await settle(t);
      await t.tap(find.text(l10nOf(t).playlistDeleteConfirm));
      await settle(t);
      expect(whereWhenDeleted, '/playlists/queues');
      expect(store.deleted, ['a']);
      expect(h.location, '/playlists/queues');
      expect(find.text(l10nOf(t).savedQueueDeleted), findsOneWidget);
      // The page never showed "not found" on its way out.
      expect(find.text(l10nOf(t).savedQueueNotFoundMessage), findsNothing);
    });

    testWidgets('a page opened from outside goes to the list', (t) async {
      final store = FakeSavedQueueStore([_q()]);
      final h = await pumpSavedQueues(
        t,
        store: store,
        start: '/playlists/queues/a',
      );
      await t.tap(byIconButton(l10nOf(t).libraryMenuMore).first);
      await pumpMenu(t);
      await tapMenuRow(t, find.text(l10nOf(t).savedQueueMenuDelete));
      await settle(t);
      await t.tap(find.text(l10nOf(t).playlistDeleteConfirm));
      await settle(t);
      expect(h.location, '/playlists/queues');
      expect(store.deleted, ['a']);
    });

    testWidgets('a failing delete: toast, queue stays, no crash', (t) async {
      final store = FakeSavedQueueStore([_q()]);
      await _openMenu(t, store: store);
      store.failWrites = true;
      await tapMenuRow(t, find.text(l10nOf(t).savedQueueMenuDelete));
      await settle(t);
      await t.tap(find.text(l10nOf(t).playlistDeleteConfirm));
      await settle(t);
      expect(find.text(l10nOf(t).savedQueueDeleteFailed), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });

  group('menu', () {
    testWidgets('rows in the drawn order on screen', (t) async {
      await _openMenu(t, queue: _q(missing: {4}));
      final l10n = l10nOf(t);
      final tiles = [
        for (final label in [
          l10n.savedQueueMenuPlay,
          l10n.savedQueueMenuAppend,
          l10n.savedQueueMenuSaveAsPlaylist,
        ])
          t.getCenter(byMenuAction(label)).dx,
      ];
      expect([...tiles]..sort(), tiles);
      expect(bySheetIconButton(l10n.libraryMenuFavoriteAll), findsOneWidget);
      final titles = [
        l10n.libraryShuffle,
        l10n.historyMenuExportM3u,
        l10n.savedQueueMenuRemoveMissing,
        l10n.savedQueueMenuDelete,
      ];
      final tops = [for (final s in titles) t.getTopLeft(find.text(s)).dy];
      expect([...tops]..sort(), tops);
    });

    testWidgets('desktop: Esc closes the menu', (t) async {
      await _openMenu(t, width: 1400);
      expect(byMenuAction(l10nOf(t).savedQueueMenuPlay), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(t);
      expect(byMenuAction(l10nOf(t).savedQueueMenuPlay), findsNothing);
    });

    testWidgets('a queue that is gone opens no menu', (t) async {
      final store = FakeSavedQueueStore([_q()]);
      await pumpSavedQueues(t, store: store);
      final context = t.element(find.byType(SavedQueueTile));
      store.set(const []);
      await openSavedQueueMenu(context, 'a');
      await settle(t);
      expect(byMenuAction(l10nOf(t).savedQueueMenuPlay), findsNothing);
      expect(find.text(l10nOf(t).libraryNotFoundMessage), findsOneWidget);
    });
  });
}
