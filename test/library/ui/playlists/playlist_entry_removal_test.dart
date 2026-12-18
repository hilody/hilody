import 'dart:async';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/data/playlists/playlist_entry_writes.dart'
    show purgeRemovedPlaylistEntries, removedEntryGraceMs;
import 'package:hilody/src/library/domain/playlists/playlist_ids.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/state/playlists/playlist_page_controller.dart';
import 'package:hilody/src/library/ui/playlists/page/playlist_entry_removal.dart';
import 'package:hilody/src/library/ui/playlists/page/playlist_page_actions.dart';
import 'package:hilody/src/library/ui/playlists/playlist_removal_toasts.dart';
import 'package:hilody/src/library/ui/playlists/page/playlist_row_shell.dart';
import 'package:hilody/src/library/ui/playlists/playlist_page.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody_ui/hilody_ui.dart' show KDestructiveButton, SelectionRow;
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../support/icon_button_finders.dart';
import '../membership/membership_invariant.dart';
import 'support/playlist_page_support.dart';
import 'support/playlist_ui_harness.dart'
    show PlaylistUiHarness, eventuallyLive, tapUndo, pumpLiveUntil;
import 'support/reorder_support.dart';

const _titles = ['Alpha', 'Bravo', 'Cello'];

/// Opens the page and enters edit mode.
Future<(PlaylistUiHarness, String)> _openEditing(
  WidgetTester t,
  List<String> titles, {
  double width = 360,
}) async {
  final (h, uid) = await openSeededPlaylist(t, titles, width: width);
  await t.tap(byAnyIconButton(pageL10n(t).plScreensEditList));
  await settlePlaylistPage(t);
  return (h, uid);
}

/// Swipes the row of [title] by [fraction] of its width (negative: left).
Future<void> _swipe(WidgetTester t, String title, double fraction) async {
  final width = t.getSize(tileOf(title).first).width;
  await t.drag(find.text(title), Offset(width * fraction, 0));
  await settlePlaylistPage(t);
}

/// Waits (bounded, real time) until [title] is no longer an entry of [uid].
Future<void> _untilGone(
  WidgetTester t,
  PlaylistUiHarness h,
  String uid,
  String title,
) => pumpLiveUntil(
  t,
  () =>
      !(shownDetail(h, uid)?.entries.any((e) => e.info.title == title) ??
          false),
  what: '$title to leave the page',
);

/// Title of the row that holds the keyboard focus, null when none does.
String? _focusedTitle() => FocusManager.instance.primaryFocus?.context
    ?.findAncestorWidgetOfExactType<SongTile>()
    ?.info
    .title;

/// A click on an edit row puts it in focus (it has no tap action).
/// The row's own focus node holds the focus (not a button inside it).
void _expectRowFocus(String title) {
  expect(_focusedTitle(), title);
  expect(FocusManager.instance.primaryFocus?.debugLabel, 'KMediaCard editing');
}

Future<void> _focusRow(WidgetTester t, String title) async {
  await t.tap(find.text(title));
  await t.pump();
}

Future<void> _pressDelete(WidgetTester t) async {
  await t.sendKeyEvent(LogicalKeyboardKey.delete);
  await settlePlaylistPage(t);
}

void main() {
  group('swipe in edit mode', () {
    for (final (name, fraction) in [('left', -0.85), ('right', 0.85)]) {
      pageTest('$name past 70 % removes the entry, with an Undo toast that '
          'puts it back in the same place', (t) async {
        final (h, uid) = await _openEditing(t, _titles);
        final l10n = pageL10n(t);
        await _swipe(t, 'Bravo', fraction);
        await _untilGone(t, h, uid, 'Bravo');
        await settlePlaylistPage(t);
        expect(find.text('Bravo'), findsNothing);
        expect(find.text(l10n.playlistRemovedEntry('Bravo')), findsOneWidget);
        await expectStoredOrder(t, h, uid, ['Alpha', 'Cello']);

        await tapUndo(t, l10n);
        await eventuallyLive(t, h, uid, (tracks) => tracks.length == 3);
        await settlePlaylistPage(t);
        await expectStoredOrder(t, h, uid, _titles);
        expect(rowOrder(t, _titles), _titles);
      });
    }

    pageTest('below 70 % and a fling leave the entry where it is', (t) async {
      final (h, uid) = await _openEditing(t, _titles);
      final width = t.getSize(tileOf('Bravo').first).width;
      await _swipe(t, 'Bravo', -0.4);
      await t.fling(find.text('Bravo'), Offset(-width * 0.4, 0), 4000);
      await settlePlaylistPage(t);
      expect(find.text('Bravo'), findsOneWidget);
      expect(
        find.text(pageL10n(t).playlistRemovedEntry('Bravo')),
        findsNothing,
      );
      await expectStoredOrder(t, h, uid, _titles);
    });

    pageTest('a failing write springs the row back and says so once', (
      t,
    ) async {
      final (h, uid) = await _openEditing(t, _titles);
      final l10n = pageL10n(t);
      h.store.removeError = StateError('disk full');
      await _swipe(t, 'Bravo', -0.85);
      await pumpLiveUntil(
        t,
        () => find.text(l10n.playlistSaveFailed).evaluate().isNotEmpty,
        what: 'the failure toast',
      );
      await settlePlaylistPage(t);
      expect(find.text(l10n.playlistSaveFailed), findsOneWidget);
      expect(find.text(l10n.playlistRemovedEntry('Bravo')), findsNothing);
      expect(find.text('Bravo'), findsOneWidget);
      await expectStoredOrder(t, h, uid, _titles);
    });

    pageTest('a slow write: the row is gone at once and stays gone', (t) async {
      final (h, uid) = await _openEditing(t, _titles);
      final l10n = pageL10n(t);
      final gate = h.store.removeGate = Completer<void>();
      await _swipe(t, 'Bravo', -0.85);
      expect(find.text('Bravo'), findsNothing);
      expect(find.text(l10n.playlistRemovedEntry('Bravo')), findsNothing);
      gate.complete();
      await _untilGone(t, h, uid, 'Bravo');
      await pumpLiveUntil(
        t,
        () =>
            find.text(l10n.playlistRemovedEntry('Bravo')).evaluate().isNotEmpty,
        what: 'the toast',
      );
      expect(find.text('Bravo'), findsNothing);
      await expectStoredOrder(t, h, uid, ['Alpha', 'Cello']);
    });
  });

  group('the ✕', () {
    pageTest('desktop: every edit row has one; it removes the entry', (
      t,
    ) async {
      final (h, uid) = await _openEditing(t, _titles, width: 1400);
      final l10n = pageL10n(t);
      final cross = find.descendant(
        of: find.byType(SongTile),
        matching: byIconButton(l10n.playlistMenuRemoveEntry),
      );
      expect(cross, findsNWidgets(3));
      await t.tap(
        find.descendant(
          of: tileOf('Bravo'),
          matching: byIconButton(l10n.playlistMenuRemoveEntry),
        ),
      );
      await settlePlaylistPage(t);
      await _untilGone(t, h, uid, 'Bravo');
      await settlePlaylistPage(t);
      expect(find.text(l10n.playlistRemovedEntry('Bravo')), findsOneWidget);
      await expectStoredOrder(t, h, uid, ['Alpha', 'Cello']);
    });

    pageTest('mobile: only a missing row has one; it removes that entry', (
      t,
    ) async {
      final (h, uid) = await _openEditing(t, ['Alpha', 'Gone*']);
      final l10n = pageL10n(t);
      final cross = find.descendant(
        of: find.byType(SongTile),
        matching: byIconButton(l10n.playlistMenuRemoveEntry),
      );
      expect(cross, findsOneWidget);
      expect(
        find.descendant(of: tileOf('Gone'), matching: cross),
        findsOneWidget,
      );
      await t.tap(cross);
      await settlePlaylistPage(t);
      await _untilGone(t, h, uid, 'Gone');
      await settlePlaylistPage(t);
      expect(find.text(l10n.playlistRemovedEntry('Gone')), findsOneWidget);
      await expectStoredOrder(t, h, uid, ['Alpha']);
    });

    pageTest('a double tap removes the entry once', (t) async {
      final (h, uid) = await _openEditing(t, _titles, width: 1400);
      final l10n = pageL10n(t);
      final cross = find.descendant(
        of: tileOf('Bravo'),
        matching: byIconButton(l10n.playlistMenuRemoveEntry),
      );
      await t.tap(cross);
      await t.tap(cross, warnIfMissed: false);
      await settlePlaylistPage(t);
      await _untilGone(t, h, uid, 'Bravo');
      await expectStoredOrder(t, h, uid, ['Alpha', 'Cello']);
    });
  });

  group('Delete on the focused row', () {
    pageTest('removes it and moves focus to the row that takes its place, '
        'again and again; the last one leaves edit mode', (t) async {
      final (h, uid) = await _openEditing(t, _titles, width: 1400);
      final l10n = pageL10n(t);
      await _focusRow(t, 'Bravo');
      expect(_focusedTitle(), 'Bravo');

      await _pressDelete(t);
      await _untilGone(t, h, uid, 'Bravo');
      await settlePlaylistPage(t);
      _expectRowFocus('Cello');

      await _pressDelete(t);
      await _untilGone(t, h, uid, 'Cello');
      await settlePlaylistPage(t);
      _expectRowFocus('Alpha');

      await _pressDelete(t);
      await _untilGone(t, h, uid, 'Alpha');
      await settlePlaylistPage(t);
      // Nothing left to edit: edit mode ends and focus stays on the page.
      expect(byAnyIconButton(l10n.plScreensEditDone), findsNothing);
      expect(_focusedTitle(), isNull);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'PlaylistPage');
      await pumpLiveUntil(
        t,
        () => h.store.committed.length == 2,
        what: 'each removal to commit its predecessor',
      );
    });

    pageTest('a held key removes one row', (t) async {
      final (h, uid) = await _openEditing(t, _titles, width: 1400);
      await _focusRow(t, 'Alpha');
      await t.sendKeyDownEvent(LogicalKeyboardKey.delete);
      await t.sendKeyRepeatEvent(LogicalKeyboardKey.delete);
      await t.sendKeyRepeatEvent(LogicalKeyboardKey.delete);
      await t.sendKeyUpEvent(LogicalKeyboardKey.delete);
      await settlePlaylistPage(t);
      await _untilGone(t, h, uid, 'Alpha');
      await expectStoredOrder(t, h, uid, ['Bravo', 'Cello']);
    });

    pageTest('does nothing outside edit mode', (t) async {
      final (h, uid) = await openSeededPlaylist(t, _titles, width: 1400);
      await _pressDelete(t);
      await expectStoredOrder(t, h, uid, _titles);
    });
  });

  group('failures of a keyboard removal', () {
    pageTest('a write that fails after the page was left throws nothing', (
      t,
    ) async {
      final (h, _) = await _openEditing(t, _titles, width: 1400);
      final gate = h.store.removeGate = Completer<void>();
      h.store.removeError = StateError('disk full');
      await _focusRow(t, 'Bravo');
      await t.sendKeyEvent(LogicalKeyboardKey.delete);
      await t.pump();
      h.router.go('/');
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      gate.complete();
      await t.runAsync(
        // reuse-ok: test-real-sleep: negative-wait: the failed write must raise nothing once it settles; takeException follows
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await t.pump(const Duration(milliseconds: 100));
      expect(t.takeException(), isNull);
    });

    pageTest('two queued removals failing together: one toast, focus on the '
        'first failed row', (t) async {
      final (h, uid) = await _openEditing(t, _titles, width: 1400);
      final l10n = pageL10n(t);
      final gate = h.store.removeGate = Completer<void>();
      h.store.removeError = StateError('disk full');
      await _focusRow(t, 'Alpha');
      await t.sendKeyEvent(LogicalKeyboardKey.delete);
      await t.pump();
      await t.pump();
      _expectRowFocus('Bravo');
      await t.sendKeyEvent(LogicalKeyboardKey.delete);
      await t.pump();
      await t.pump();
      expect(find.text('Alpha'), findsNothing);
      expect(find.text('Bravo'), findsNothing);
      gate.complete();
      await pumpLiveUntil(
        t,
        () => find.text(l10n.playlistSaveFailed).evaluate().isNotEmpty,
        what: 'the failure toast',
      );
      await settlePlaylistPage(t);
      expect(find.text(l10n.playlistSaveFailed), findsOneWidget);
      expect(find.text(l10n.playlistRemovedEntry('Alpha')), findsNothing);
      expect(rowOrder(t, _titles), _titles);
      await expectStoredOrder(t, h, uid, _titles);
      _expectRowFocus('Alpha');
    });
  });

  group('undo', () {
    pageTest('a second removal commits the first', (t) async {
      final (h, uid) = await _openEditing(t, _titles);
      await _swipe(t, 'Alpha', -0.85);
      await _untilGone(t, h, uid, 'Alpha');
      await settlePlaylistPage(t);
      expect(h.store.committed, isEmpty);
      await _swipe(t, 'Bravo', 0.85);
      await _untilGone(t, h, uid, 'Bravo');
      await pumpLiveUntil(
        t,
        () => h.store.committed.length == 1,
        what: 'commit',
      );
      expect(h.store.committed.single.entryUids, hasLength(1));
    });

    pageTest('after the page is left the toast still undoes (store path)', (
      t,
    ) async {
      final (h, uid) = await _openEditing(t, _titles);
      final l10n = pageL10n(t);
      // Short pumps only: the toast closes (and commits) after its duration.
      final width = t.getSize(tileOf('Bravo').first).width;
      await t.drag(find.text('Bravo'), Offset(-width * 0.85, 0));
      await _untilGone(t, h, uid, 'Bravo');
      await t.pump(const Duration(milliseconds: 300));
      h.router.go('/');
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Bravo'), findsNothing);
      expect(
        h.container.read(playlistPageProvider(uid).exists),
        isFalse,
        reason: 'the undo has to take the store path',
      );
      await tapUndo(t, l10n);
      await eventuallyLive(t, h, uid, (tracks) => tracks.length == 3);
      expect(find.text(l10n.libraryMenuUndoFailed), findsNothing);
    });

    pageTest('undoing a removal already committed says so', (t) async {
      final (h, uid) = await _openEditing(t, _titles);
      final l10n = pageL10n(t);
      await _swipe(t, 'Bravo', -0.85);
      await _untilGone(t, h, uid, 'Bravo');
      await settlePlaylistPage(t);
      // The toast's removal is committed behind its back (what its timeout
      // or the next removal does).
      await t.runAsync(
        () => h.container.read(playlistRemovalHolderProvider).commitPending(),
      );
      await pumpLiveUntil(
        t,
        () => h.store.committed.isNotEmpty,
        what: 'commit',
      );
      await tapUndo(t, l10n);
      await pumpLiveUntil(
        t,
        () => find.text(l10n.libraryMenuUndoFailed).evaluate().isNotEmpty,
        what: 'the undo failure toast',
      );
    });
  });

  group('Favorites', () {
    pageTest('the swipe un-hearts the song; undo hearts it again, in place', (
      t,
    ) async {
      final h = await pumpPlaylistPage(t, uid: PlaylistUids.favorites);
      await seedFavorites(t, h, _titles);
      await settlePlaylistPage(t);
      final l10n = pageL10n(t);
      final bravo = shownDetail(
        h,
        PlaylistUids.favorites,
      )!.entries.singleWhere((e) => e.info.title == 'Bravo').info.id;
      // Nothing on the page watches the heart: keep the answer alive.
      final heart = h.container.listen(isFavoriteProvider(bravo), (_, _) {});
      addTearDown(heart.close);
      await pumpLiveUntil(
        t,
        () => heart.read(),
        what: 'Bravo to be a favorite',
      );
      await t.tap(byAnyIconButton(l10n.plScreensEditList));
      await settlePlaylistPage(t);
      await _swipe(t, 'Bravo', -0.85);
      await pumpLiveUntil(
        t,
        () => !heart.read(),
        what: 'Bravo to be un-hearted',
      );
      await settlePlaylistPage(t);
      expect(find.text(l10n.playlistRemovedFavorite('Bravo')), findsOneWidget);

      await tapUndo(t, l10n);
      await pumpLiveUntil(
        t,
        () => heart.read(),
        what: 'Bravo to be a favorite again',
      );
      await settlePlaylistPage(t);
      expect(rowOrder(t, _titles), _titles);
    });

    pageTest(
      'online song on Favorites page: Cancel keeps row & restores focus; check off keeps library; check on removes & Undo restores position',
      (t) async {
        final h = await pumpPlaylistPage(
          t,
          uid: PlaylistUids.favorites,
          width: 1400,
          overrides: [
            extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
          ],
        );
        late int remoteId;
        late int otherPlaylist;
        await t.runAsync(() async {
          final alpha = await h.fixture.track('Alpha');
          final remoteSrc = await addSource(
            h.fixture.db,
            kind: SourceKind.plugin,
            name: 'Audius',
            root: 'audius',
          );
          remoteId = await addTrack(
            h.fixture.db,
            remoteSrc,
            locator: 'fav-r1',
            title: 'Blinding Lights',
            status: TrackStatus.remote,
          );
          final cello = await h.fixture.track('Cello');
          await h.fixture.repo.addToPlaylists(
            tracks: [alpha, TrackId(remoteId), cello],
            playlistUids: [PlaylistUids.favorites],
          );
          otherPlaylist = await addPlaylist(
            h.fixture.db,
            uid: 'pl-keep',
            name: 'Chill',
          );
          await addEntry(
            h.fixture.db,
            otherPlaylist,
            remoteId,
            sortKey: 'a0',
            uid: 'e-keep',
          );
        });
        await settlePlaylistPage(t);
        final l10n = pageL10n(t);

        await t.tap(byAnyIconButton(l10n.plScreensEditList));
        await settlePlaylistPage(t);

        // 1) Delete key on remote row -> Cancel restores focus and keeps row.
        await _focusRow(t, 'Blinding Lights');
        _expectRowFocus('Blinding Lights');
        await t.sendKeyEvent(LogicalKeyboardKey.delete);
        await settlePlaylistPage(t);
        expect(find.text(l10n.libraryUnfavoriteTitleOne), findsOneWidget);
        await t.tap(find.text('Cancel'));
        await settlePlaylistPage(t);
        expect(rowOrder(t, ['Alpha', 'Blinding Lights', 'Cello']), [
          'Alpha',
          'Blinding Lights',
          'Cello',
        ]);
        _expectRowFocus('Blinding Lights');

        // 2) Delete key -> check OFF -> removes via page with Undo, stays in Library & Chill.
        await t.sendKeyEvent(LogicalKeyboardKey.delete);
        await settlePlaylistPage(t);
        await t.tap(find.text(l10n.libraryFavoriteRemove));
        await _untilGone(t, h, PlaylistUids.favorites, 'Blinding Lights');
        await settlePlaylistPage(t);
        expect(
          find.text(l10n.playlistRemovedFavorite('Blinding Lights')),
          findsOneWidget,
        );
        var trackRow = await t.runAsync(
          () => (h.fixture.db.select(
            h.fixture.db.tracks,
          )..where((r) => r.id.equals(remoteId))).getSingle(),
        );
        expect(trackRow!.inLibrary, 1);

        // Undo puts it back at the middle position.
        await tapUndo(t, l10n);
        await eventuallyLive(
          t,
          h,
          PlaylistUids.favorites,
          (tracks) => tracks.length == 3,
        );
        await settlePlaylistPage(t);
        expect(rowOrder(t, ['Alpha', 'Blinding Lights', 'Cello']), [
          'Alpha',
          'Blinding Lights',
          'Cello',
        ]);

        // 3) Swipe -> check ON -> drops row from open Favorites page, removes from library & Chill; Undo brings back at same position.
        await _swipe(t, 'Blinding Lights', -0.85);
        await t.tap(find.byType(SelectionRow));
        await t.pumpAndSettle();
        await t.tap(find.byType(KDestructiveButton));
        await _untilGone(t, h, PlaylistUids.favorites, 'Blinding Lights');
        await settlePlaylistPage(t);

        expect(find.text('Blinding Lights'), findsNothing);
        expect(
          find.text(l10n.libraryUnfavoritedAndRemovedOne('Blinding Lights')),
          findsOneWidget,
        );
        trackRow = await t.runAsync(
          () => (h.fixture.db.select(
            h.fixture.db.tracks,
          )..where((r) => r.id.equals(remoteId))).getSingle(),
        );
        expect(trackRow!.inLibrary, 0);
        await t.runAsync(() => expectLibraryMembershipInvariant(h.fixture.db));

        await tapUndo(t, l10n);
        await eventuallyLive(
          t,
          h,
          PlaylistUids.favorites,
          (tracks) => tracks.length == 3,
        );
        await settlePlaylistPage(t);
        expect(rowOrder(t, ['Alpha', 'Blinding Lights', 'Cello']), [
          'Alpha',
          'Blinding Lights',
          'Cello',
        ]);
        trackRow = await t.runAsync(
          () => (h.fixture.db.select(
            h.fixture.db.tracks,
          )..where((r) => r.id.equals(remoteId))).getSingle(),
        );
        expect(trackRow!.inLibrary, 1);
        await t.runAsync(() => expectLibraryMembershipInvariant(h.fixture.db));
      },
    );

    pageTest(
      'online song on Favorites page: second copy added while dialog is open re-asks; long dialog plus GC keeps Undo working',
      (t) async {
        final h = await pumpPlaylistPage(
          t,
          uid: PlaylistUids.favorites,
          width: 1400,
          overrides: [
            extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
          ],
        );
        late int remoteId;
        late int chillPlaylist;
        await t.runAsync(() async {
          final alpha = await h.fixture.track('Alpha');
          final remoteSrc = await addSource(
            h.fixture.db,
            kind: SourceKind.plugin,
            name: 'Audius',
            root: 'audius',
          );
          remoteId = await addTrack(
            h.fixture.db,
            remoteSrc,
            locator: 'fav-r-guard',
            title: 'Blinding Lights',
            status: TrackStatus.remote,
          );
          await h.fixture.db.customStatement(
            'UPDATE tracks SET in_library = 1, added_at = 777 WHERE id = ?',
            [remoteId],
          );
          final cello = await h.fixture.track('Cello');
          await h.fixture.repo.addToPlaylists(
            tracks: [alpha, TrackId(remoteId), cello],
            playlistUids: [PlaylistUids.favorites],
          );
          chillPlaylist = await addPlaylist(
            h.fixture.db,
            uid: 'pl-fav-guard',
            name: 'Chill',
          );
          await addEntry(
            h.fixture.db,
            chillPlaylist,
            remoteId,
            sortKey: 'a0',
            uid: 'e-fav-1',
            now: 1200,
          );
        });
        await settlePlaylistPage(t);
        final l10n = pageL10n(t);

        Future<List<(String, String)>> chillLive() async {
          final rows = (await t.runAsync(
            () => h.fixture.db
                .customSelect(
                  'SELECT uid, sort_key FROM playlist_entries '
                  'WHERE playlist_id = ? AND deleted_at IS NULL '
                  'ORDER BY sort_key, uid',
                  variables: [Variable.withInt(chillPlaylist)],
                )
                .get(),
          ))!;
          return [
            for (final r in rows)
              (r.read<String>('uid'), r.read<String>('sort_key')),
          ];
        }

        final pageCtx = t.element(find.byType(PlaylistPage));
        final entry = shownDetail(
          h,
          PlaylistUids.favorites,
        )!.entries.singleWhere((e) => e.info.title == 'Blinding Lights');
        var clock = 3000;

        // Open dialog through the Favorites page removal path.
        final removal = removeEntryOnPage(
          pageCtx,
          PlaylistUids.favorites,
          entry,
          now: () => clock,
        );
        await settlePlaylistPage(t);
        expect(find.text(l10n.libraryUnfavoriteTitleOne), findsOneWidget);

        // 1) Add a second copy to Chill while the dialog is open -> must re-ask without writing.
        await t.runAsync(
          () => addEntry(
            h.fixture.db,
            chillPlaylist,
            remoteId,
            sortKey: 'a1',
            uid: 'e-fav-2',
            now: 1500,
          ),
        );
        await t.tap(find.byType(SelectionRow));
        await t.pumpAndSettle();
        await t.tap(find.byType(KDestructiveButton));
        await settlePlaylistPage(t);

        expect(find.text(l10n.libraryUnfavoriteTitleOne), findsOneWidget);
        expect(await chillLive(), [('e-fav-1', 'a0'), ('e-fav-2', 'a1')]);
        var trackRow = await t.runAsync(
          () => (h.fixture.db.select(
            h.fixture.db.tracks,
          )..where((r) => r.id.equals(remoteId))).getSingle(),
        );
        expect(trackRow!.inLibrary, 1);

        // 2) Dialog stays open past GC grace -> timestamp taken after confirm protects Undo.
        clock += 2 * removedEntryGraceMs;
        await t.tap(find.byType(SelectionRow));
        await t.pumpAndSettle();
        await t.tap(find.byType(KDestructiveButton));
        await _untilGone(t, h, PlaylistUids.favorites, 'Blinding Lights');
        await settlePlaylistPage(t);
        expect(await removal, PageRemoval.removed);
        expect(await chillLive(), isEmpty);

        final purged = (await t.runAsync(
          () => purgeRemovedPlaylistEntries(
            h.fixture.db,
            before: clock - removedEntryGraceMs,
          ),
        ))!;
        expect(purged, 0);

        await tapUndo(t, l10n);
        await eventuallyLive(
          t,
          h,
          PlaylistUids.favorites,
          (tracks) => tracks.length == 3,
        );
        await settlePlaylistPage(t);
        expect(rowOrder(t, ['Alpha', 'Blinding Lights', 'Cello']), [
          'Alpha',
          'Blinding Lights',
          'Cello',
        ]);
        expect(await chillLive(), [('e-fav-1', 'a0'), ('e-fav-2', 'a1')]);
        trackRow = await t.runAsync(
          () => (h.fixture.db.select(
            h.fixture.db.tracks,
          )..where((r) => r.id.equals(remoteId))).getSingle(),
        );
        expect(trackRow!.inLibrary, 1);
        expect(trackRow.addedAt, 777);
        await t.runAsync(() => expectLibraryMembershipInvariant(h.fixture.db));
      },
    );
  });

  group('the shell of a row', () {
    testWidgets('registers its focus node by entry and drops it on dispose', (
      t,
    ) async {
      final r = PlaylistEntryRemoval(
        context: () => t.element(find.byType(PlaylistRowShell)),
        uid: () => 'p',
        rows: () => const [],
        pageFocus: FocusNode(),
      );
      await t.pumpWidget(
        PlaylistRowShell(
          uid: 'e1',
          removal: r,
          child: const SizedBox(width: 10, height: 10),
        ),
      );
      expect(r.rowNodes.keys, ['e1']);
      await t.pumpWidget(const SizedBox());
      expect(r.rowNodes, isEmpty);
    });
  });
}
