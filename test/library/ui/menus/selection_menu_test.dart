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
import 'package:hilody/src/library/state/membership/membership_providers.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/open_menu.dart';
import 'package:hilody/src/library/ui/menus/selection_menu.dart';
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
import 'menu_fixtures.dart';

MenuSpec _menu({bool allFavorite = false, int count = 4, SongKinds? kinds}) =>
    buildSelectionMenu(
      SelectionMenuData(
        ids: trackIds(count),
        durationMs: 720000,
        allFavorite: allFavorite,
        kinds: kinds ?? (local: count, remote: 0),
      ),
      env(),
    );

void main() {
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
    expect(rowIds(spec.groups), [MenuItemId.shuffle, MenuItemId.advanced]);
    expect(rowIds(spec.advanced), [
      MenuItemId.ai,
      MenuItemId.hide,
      MenuItemId.delete,
    ]);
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
    expect(spec.queueIds, trackIds(4));
    expect(rowOf(spec, MenuItemId.delete).subtitle, '4 files');
    expect(rowOf(spec, MenuItemId.ai).pro, isFalse);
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
    'Advanced rows adapt for local-only, mixed, and online-only selections',
    () {
      final local = _menu();
      expect(rowOf(local, MenuItemId.hide).soon, isFalse);
      expect(rowOf(local, MenuItemId.hide).active, isTrue);
      expect(rowOf(local, MenuItemId.hide).action, isA<RunAction>());

      final mixed = _menu(kinds: (local: 3, remote: 1));
      expect(rowIds(mixed.advanced), [
        MenuItemId.ai,
        MenuItemId.hide,
        MenuItemId.delete,
      ]);
      expect(rowOf(mixed, MenuItemId.hide).active, isTrue);
      expect(
        rowOf(mixed, MenuItemId.hide).subtitle,
        '3 local songs: keep files · 1 online song: remove',
      );
      expect(rowOf(mixed, MenuItemId.delete).subtitle, '3 files');

      final onlineOnly = _menu(count: 3, kinds: (local: 0, remote: 3));
      expect(rowIds(onlineOnly.advanced), [MenuItemId.ai, MenuItemId.library]);
      final remove = rowOf(onlineOnly, MenuItemId.library);
      expect(remove.title, 'Remove from library');
      expect(remove.subtitle, '3 online songs');
      expect(remove.icon, KIcons.removeFromLibrary);
      expect(remove.active, isTrue);
      expect(hasRow(onlineOnly, MenuItemId.delete), isFalse);

      final noneInLibrary = _menu(count: 1, kinds: (local: 0, remote: 0));
      expect(rowIds(noneInLibrary.advanced), [MenuItemId.ai]);
      expect(hasRow(noneInLibrary, MenuItemId.hide), isFalse);
      expect(hasRow(noneInLibrary, MenuItemId.delete), isFalse);
      expect(hasRow(noneInLibrary, MenuItemId.library), isFalse);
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
      await tester.tap(find.text('Advanced'));
      await tester.pumpAndSettle();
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
