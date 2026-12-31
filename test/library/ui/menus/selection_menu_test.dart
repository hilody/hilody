import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/browse/song_ids_query.dart';
import 'package:hilody/src/library/domain/browse/list_sort.dart';
import 'package:hilody/src/library/domain/browse/song_scope.dart';
import 'package:hilody/src/library/domain/browse/sort_order.dart';
import 'package:hilody/src/library/domain/membership/library_membership.dart';
import 'package:hilody/src/library/domain/playlists/playlist_models.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/library/state/playlists/playlist_providers.dart';
import 'package:hilody/src/library/state/membership/membership_providers.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/ask_ai_entry.dart';
import 'package:hilody/src/library/ui/menus/open_menu.dart';
import 'package:hilody/src/library/ui/menus/selection_menu.dart';
import 'package:hilody/src/library/ui/songs/song_tile.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show KIcons, buildHilodyTheme, packTitles;
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../support/memory_settings_store.dart';
import '../../browse/support/library_fixture.dart';
import '../membership/membership_invariant.dart';
import '../../../support/fake_playback_commands.dart';
import '../../../support/icon_button_finders.dart';
import '../selection/selection_support.dart';
import '../add_to_playlist/support/flow_harness.dart'
    show pumpUntilFound, pressAdd;
import '../support/ui_harness.dart';
import 'menu_pump.dart';
import 'menu_fixtures.dart';

class _Entry extends Fake implements AskAiEntry {}

MenuSpec _menu({
  bool allFavorite = false,
  bool canEdit = true,
  int count = 4,
  SongKinds? kinds,
}) => buildSelectionMenu(
  SelectionMenuData(
    ids: trackIds(count),
    durationMs: 720000,
    allFavorite: allFavorite,
    canEdit: canEdit,
    kinds: kinds ?? (local: count, remote: 0),
  ),
  env(),
);

void main() {
  testWidgets('Playlist adds in selection order and ends selection', (
    tester,
  ) async {
    final h = await pumpSelection(tester);
    final ids = await allIds(h);
    final order = [ids[3], ids[0]];
    final store = h.container.read(playlistStoreProvider);
    final uid = await store.createPlaylist(name: 'Mix', tracks: const []);
    h.selection.addRange(order);
    await tester.pump();
    await tester.tap(byIconButton('Options for the selection'));
    await pumpMenu(tester);
    await tester.tap(byMenuAction(l10n.libraryMenuAddToPlaylist));
    await pumpUntilFound(tester, find.text('Mix'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mix'));
    await tester.pumpAndSettle();
    await pressAdd(tester);
    await pumpMenu(tester);
    expect(h.selected.ids, isEmpty);
    expect((await store.loadPlaylist(uid))!.playableIds, order);
    await unmountApp(tester);
  });
  for (final keep in [0, 1, 2]) {
    test('selection places Play and Edit with $keep offline actions', () {
      final spec = buildSelectionMenu(
        SelectionMenuData(
          ids: trackIds(3),
          durationMs: 500,
          allFavorite: false,
          kinds: (local: 3, remote: 0),
          keep: [
            for (var i = 0; i < keep; i++)
              MenuItemSpec(
                MenuItemId.keepOffline,
                icon: KIcons.heart,
                title: 'Keep $i',
              ),
          ],
        ),
        MenuEnv(
          l10n: l10n,
          canReveal: true,
          pathOf: (_) => null,
          askAi: _Entry(),
        ),
      );
      expect(rowIds(spec.groups), <MenuItemId>[
        .play,
        .shuffle,
        for (var i = 0; i < keep; i++) .keepOffline,
        if (keep == 0) .ai,
        .edit,
        if (keep == 0) .hide,
      ]);
      expect(rowIds(spec.advanced), <MenuItemId>[
        if (keep > 0) ...[.ai, .hide],
      ]);
      expect(rowOf(spec, MenuItemId.edit).subtitle, '3 songs');
      expect(spec.tiles, <MenuItemId>[.playNext, .queueAppend, .playlist]);
    });
  }
  testWidgets(
    'Play and Edit use the picked order and leave the selection intact',
    (tester) async {
      final playback = FakePlaybackCommands();
      final h = await pumpSelection(tester, playback: playback);
      final ids = await allIds(h);
      final order = [ids[3], ids[0], ids[2]];
      h.selection.addRange(order);
      await tester.pump();
      Future<void> open() async {
        await tester.tap(byIconButton('Options for the selection'));
        await pumpMenu(tester);
      }

      await open();
      await tester.tap(find.text('Play'));
      await pumpMenu(tester);
      final call = playback.calls.single as PlayTracksCall;
      expect(call.tracks, order);
      expect(call.shuffle, isFalse);
      expect(call.context.kind, PlayContextKind.selection);
      expect(h.selected.ids, order);
      await open();
      await tester.tap(find.text('Edit info'));
      await pumpMenu(tester);
      expect(find.text('Edit 3 songs'), findsOneWidget);
      expect(h.selected.ids, order);
      await unmountApp(tester);
    },
  );
  for (final fromRow in [false, true]) {
    testWidgets(
      'a removed source dims Edit from the ${fromRow ? "song row" : "panel"}',
      (tester) async {
        final h = await pumpSelection(tester, width: fromRow ? 1280 : 390);
        final ids = await allIds(h);
        await h.db.customStatement('UPDATE sources SET deleted_at = 1');
        h.selection.addRange(ids.take(2));
        await h.settle(tester);
        if (fromRow) {
          final click = await tester.startGesture(
            tester.getCenter(find.byType(SongTile).first),
            kind: PointerDeviceKind.mouse,
            buttons: kSecondaryMouseButton,
          );
          await click.up();
        } else {
          await tester.tap(byIconButton('Options for the selection'));
        }
        await pumpMenu(tester);
        expect(find.text('2 songs selected'), findsOneWidget);
        expect(find.text(l10n.tagEditNothing), findsOneWidget);
        await tester.tap(find.text('Edit info'), warnIfMissed: false);
        await pumpMenu(tester);
        expect(find.text('Edit 2 songs'), findsNothing);
        expect(find.text(l10n.tagEditNothing), findsOneWidget);
        await unmountApp(tester);
      },
    );
  }

  test('packTitles abbreviates, packs, and restores titles in order', () {
    expect(
      packTitles(
        ['Shape of You by Ed Sheeran', 'Blinding Lights', 'Ocean Eyes'],
        3,
        (value) => value.length <= 35,
      ),
      'Shape of You…, Blinding Lights +1',
    );
    expect(
      packTitles(['One', 'Two', 'Three'], 5, (value) => value.length <= 8),
      'One +4',
    );
  });

  test(
    'packTitles keeps the count suffix when the first title is too long',
    () {
      final value = packTitles(
        ['A very very very long song title'],
        3,
        (candidate) => candidate.length <= 10,
      );
      expect(value, 'A very… +2');
      expect(value, contains('+2'));
    },
  );

  test('header, rows and action bar', () {
    final spec = _menu();
    expect(spec.header.title, '4 songs selected');
    expect(spec.header.subtitle, '12 min');
    expect(rowIds(spec.groups), <MenuItemId>[.play, .shuffle, .edit, .hide]);
    expect(rowIds(spec.advanced), isEmpty);
    expect(spec.actionBar?.kind, MenuBarKind.collection);
    expect(
      spec.actionBar?.playlistAction,
      MenuAction.addToPlaylist(
        AddToPlaylistRequest(
          tracks: trackIds(4),
          sourceLabel: '',
          fromSelection: true,
        ),
      ),
    );
    expect(spec.actionBar!.queueIds, trackIds(4));
    expect(hasRow(spec, MenuItemId.delete), isFalse);
    expect(hasRow(spec, MenuItemId.ai), isFalse);
  });

  test('shuffle plays the selection in a selection context', () {
    final action = rowOf(_menu(), MenuItemId.shuffle).action as PlayAction;
    expect(action.shuffle, isTrue);
    expect(action.ids, trackIds(4));
    expect(action.context.kind, PlayContextKind.selection);
  });

  test('favorite bar reflects allFavorite state', () {
    expect(_menu().actionBar!.favoriteOn, isFalse);
    expect(_menu().actionBar!.favoriteIds, trackIds(4));
    final all = _menu(allFavorite: true);
    expect(all.actionBar!.favoriteOn, isTrue);
  });

  test('track actions compare their id lists by element', () {
    expect(
      FavoriteAction(trackIds(3), on: true),
      FavoriteAction(trackIds(3), on: true),
    );
    expect(
      FavoriteAction(trackIds(3), on: true) ==
          FavoriteAction(trackIds(2), on: true),
      isFalse,
    );
    expect(
      FavoriteAction(trackIds(3), on: true) ==
          FavoriteAction(trackIds(3), on: false),
      isFalse,
    );
  });

  test(
    'Removal rows adapt for local-only, mixed, and online-only selections',
    () {
      final local = _menu();
      expect(rowOf(local, MenuItemId.hide).soon, isFalse);
      expect(rowOf(local, MenuItemId.hide).active, isTrue);
      expect(rowOf(local, MenuItemId.hide).action, isA<RunAction>());

      final mixed = _menu(kinds: (local: 3, remote: 1));
      expect(rowIds(mixed.advanced), isEmpty);
      expect(rowOf(mixed, MenuItemId.hide).active, isTrue);
      expect(
        rowOf(mixed, MenuItemId.hide).subtitle,
        '3 local songs: keep files · 1 online song: remove',
      );
      expect(hasRow(mixed, MenuItemId.delete), isFalse);

      final onlineOnly = _menu(count: 3, kinds: (local: 0, remote: 3));
      expect(onlineOnly.advanced, isEmpty);
      expect(rowIds(onlineOnly.groups), <MenuItemId>[
        .play,
        .shuffle,
        .edit,
        .libraryRemove,
      ]);
      final remove = rowOf(onlineOnly, MenuItemId.libraryRemove);
      expect(remove.title, 'Remove from library');
      expect(remove.subtitle, '3 online songs');
      expect(remove.icon, KIcons.removeFromLibrary);
      expect(remove.active, isTrue);
      expect(hasRow(onlineOnly, MenuItemId.delete), isFalse);

      final noneInLibrary = _menu(
        count: 1,
        canEdit: false,
        kinds: (local: 0, remote: 0),
      );
      expect(rowIds(noneInLibrary.advanced), isEmpty);
      expect(rowOf(noneInLibrary, MenuItemId.edit).active, isFalse);
      expect(
        rowOf(noneInLibrary, MenuItemId.edit).subtitle,
        l10n.tagEditNothing,
      );
      expect(hasRow(noneInLibrary, MenuItemId.hide), isFalse);
      expect(hasRow(noneInLibrary, MenuItemId.delete), isFalse);
      expect(hasRow(noneInLibrary, MenuItemId.libraryRemove), isFalse);
    },
  );

  testWidgets(
    'tapping mixed Remove from library through openSelectionMenu updates DB, clears selection, and supports Undo',
    (tester) async {
      final db = openTestDb();
      addTearDown(db.close);
      final localSrc = await addSource(db, name: 'Music');
      final remoteSrc = await addSource(
        db,
        kind: SourceKind.plugin,
        name: 'Audius',
        root: 'audius',
      );
      final local1 = TrackId(
        await addLibraryTrack(
          db,
          source: localSrc,
          locator: 'l-1.flac',
          title: 'Ocean Eyes',
        ),
      );
      final r1 = TrackId(
        await addLibraryTrack(
          db,
          source: remoteSrc,
          locator: 'r-1',
          title: 'Blinding Lights',
          status: TrackStatus.remote,
        ),
      );
      final other = TrackId(
        await addLibraryTrack(
          db,
          source: localSrc,
          locator: 'l-2.flac',
          title: 'Untouched',
        ),
      );
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        ],
      );
      addTearDown(container.dispose);
      await container.read(libraryMembershipProvider).addRemote([r1], 1500);
      container.read(librarySelectionProvider.notifier).selectAll([local1, r1]);

      late BuildContext ctx;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: buildHilodyTheme(brightness: Brightness.light),
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (c) {
                  ctx = c;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );

      final menu = openSelectionMenu(ctx);
      await tester.pumpAndSettle();
      expect(find.text('Advanced'), findsNothing);
      await tester.tap(find.text('Remove from library'));
      await tester.pumpAndSettle();

      expect(find.text('Remove 2 songs from library?'), findsOneWidget);
      await tester.tap(find.text('Remove 2 songs'));
      await tester.pumpAndSettle();
      await menu;

      Future<List<TrackId>> visible() => songIds(
        db,
        const SongScope.all(),
        SortOrder.by(SortCriterion.title),
        '',
      );
      expect(await visible(), [other]);
      expect(container.read(librarySelectionProvider).ids, isEmpty);
      await expectLibraryMembershipInvariant(db);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(await visible(), unorderedEquals([local1, r1, other]));
      await expectLibraryMembershipInvariant(db);
    },
  );
}
