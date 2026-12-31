import 'dart:async';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/l10n/gen/app_localizations_vi.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/data/browse/song_ids_query.dart';
import 'package:hilody/src/library/data/browse/throttled_query.dart';
import 'package:hilody/src/library/data/playlists/playlist_entry_writes.dart'
    show purgeRemovedPlaylistEntries, removedEntryGraceMs;
import 'package:hilody/src/library/domain/browse/list_sort.dart';
import 'package:hilody/src/library/domain/browse/song_scope.dart';
import 'package:hilody/src/library/domain/browse/sort_order.dart';
import 'package:hilody/src/library/state/browse/selection_providers.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/state/playlists/playlist_page_controller.dart';
import 'package:hilody/src/library/state/playlists/playlist_providers.dart';
import 'package:hilody/src/library/ui/info/open_song_info.dart';
import 'package:hilody/src/library/ui/info/song_info_actions.dart';
import 'package:hilody/src/library/data/membership/saved_item_writes.dart'
    show saveItemWrite;
import 'package:hilody/src/library/domain/membership/saved_items.dart'
    show SavedItemSnapshot;
import 'package:hilody/src/library/ui/membership/favorite_flows.dart';
import 'package:hilody/src/library/ui/membership/membership_texts.dart';
import 'package:hilody/src/library/ui/menus/menu_action_runner.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/open_menu.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/platform/state/file_manager_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show
        KChip,
        KSheetToastHost,
        KDestructiveButton,
        KOverlayPageScope,
        KPullPage,
        SelectionRow,
        buildHilodyTheme;
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../support/icon_button_finders.dart';
import '../../../support/memory_settings_store.dart';
import '../../browse/support/library_fixture.dart';
import '../menus/menu_fakes.dart';
import 'membership_invariant.dart';

Future<BuildContext> _pumpHost(
  WidgetTester tester,
  ProviderContainer container, {
  Locale locale = const Locale('en'),
  double textScale = 1.0,
}) async {
  late BuildContext captured;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              captured = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    ),
  );
  return captured;
}

Future<List<TrackId>> _visibleIds(AppDatabase db) =>
    songIds(db, const SongScope.all(), SortOrder.by(SortCriterion.title), '');

Future<Set<TrackId>> _favoriteIds(AppDatabase db) async {
  final rows = await db
      .customSelect(
        'SELECT e.track_id FROM playlist_entries e '
        'JOIN playlists p ON p.id = e.playlist_id '
        'WHERE p.uid = ? AND p.deleted_at IS NULL AND e.deleted_at IS NULL',
        variables: [Variable.withString(favoritesPlaylistUid)],
      )
      .get();
  return {for (final r in rows) TrackId(r.read<int>('track_id'))};
}

Future<List<({String uid, int? deletedAt})>> _favoriteEntriesForTrack(
  AppDatabase db,
  TrackId id,
) async {
  final rows = await db
      .customSelect(
        'SELECT e.uid, e.deleted_at FROM playlist_entries e '
        'JOIN playlists p ON p.id = e.playlist_id '
        'WHERE p.uid = ? AND e.track_id = ?',
        variables: [
          Variable.withString(favoritesPlaylistUid),
          Variable.withInt(id.value),
        ],
      )
      .get();
  return [
    for (final r in rows)
      (
        uid: r.read<String>('uid'),
        deletedAt: r.readNullable<int>('deleted_at'),
      ),
  ];
}

Future<List<({String uid, String sortKey, int addedAt, int? deletedAt})>>
_playlistEntries(AppDatabase db, int playlistId) async {
  final rows = await db
      .customSelect(
        'SELECT uid, sort_key, added_at, deleted_at FROM playlist_entries '
        'WHERE playlist_id = ? ORDER BY sort_key, uid',
        variables: [Variable.withInt(playlistId)],
      )
      .get();
  return [
    for (final r in rows)
      (
        uid: r.read<String>('uid'),
        sortKey: r.read<String>('sort_key'),
        addedAt: r.read<int>('added_at'),
        deletedAt: r.readNullable<int>('deleted_at'),
      ),
  ];
}

void main() {
  final vi = AppLocalizationsVi();
  final en = AppLocalizationsEn();

  group('unfavorite texts', () {
    test('single song with and without playlists in vi and en', () {
      final noPl = unfavoriteDialogText(
        vi,
        total: 1,
        remoteCount: 1,
        inPlaylists: 0,
        singleTitle: 'Blinding Lights',
      );
      expect(noPl.title, 'Bỏ khỏi Yêu thích?');
      expect(noPl.body, '“Blinding Lights” sẽ không còn trong Yêu thích.');
      expect(noPl.checkLabel, 'Bỏ luôn khỏi thư viện');
      expect(noPl.checkSubtitle, isNull);
      expect(noPl.confirmLabel, 'Bỏ khỏi Yêu thích');
      expect(noPl.confirmLabelChecked, 'Bỏ khỏi thư viện');
      expect(noPl.destructiveWhenChecked, isFalse);

      final withPl = unfavoriteDialogText(
        vi,
        total: 1,
        remoteCount: 1,
        inPlaylists: 1,
        singleTitle: 'Blinding Lights',
      );
      expect(
        withPl.checkSubtitle,
        'Bài cũng bị bỏ khỏi playlist, nhưng vẫn còn trong Lịch sử.',
      );
      expect(withPl.destructiveWhenChecked, isTrue);

      final enSingle = unfavoriteDialogText(
        en,
        total: 1,
        remoteCount: 1,
        inPlaylists: 1,
        singleTitle: 'Blinding Lights',
      );
      expect(enSingle.title, 'Remove from Favorites?');
      expect(
        enSingle.body,
        '“Blinding Lights” will no longer be in Favorites.',
      );
      expect(enSingle.checkLabel, 'Also remove from library');
      expect(
        enSingle.checkSubtitle,
        'It will also be removed from playlists, but stays in History.',
      );
      expect(enSingle.confirmLabelChecked, 'Remove from library');
    });

    test('bulk mixed selection texts and plurals in vi and en', () {
      final bulkVi = unfavoriteDialogText(
        vi,
        total: 4,
        remoteCount: 2,
        inPlaylists: 1,
      );
      expect(bulkVi.title, 'Bỏ 4 bài khỏi Yêu thích?');
      expect(bulkVi.body, '4 bài sẽ không còn trong Yêu thích.');
      expect(bulkVi.checkLabel, 'Bỏ luôn 2 bài trực tuyến khỏi thư viện');
      expect(
        bulkVi.checkSubtitle,
        '1 bài cũng bị bỏ khỏi playlist; các bài vẫn còn trong Lịch sử.',
      );
      expect(bulkVi.confirmLabel, 'Bỏ 4 bài');
      expect(bulkVi.confirmLabelChecked, 'Bỏ khỏi thư viện');
      expect(bulkVi.destructiveWhenChecked, isTrue);

      final oneEn = unfavoriteDialogText(
        en,
        total: 2,
        remoteCount: 1,
        inPlaylists: 1,
      );
      expect(oneEn.title, 'Remove 2 songs from Favorites?');
      expect(oneEn.checkLabel, 'Also remove 1 online song from library');
      expect(
        oneEn.checkSubtitle,
        '1 song will also be removed from playlists; it stays in History.',
      );

      final fiveEn = unfavoriteDialogText(
        en,
        total: 5,
        remoteCount: 5,
        inPlaylists: 5,
      );
      expect(fiveEn.title, 'Remove 5 songs from Favorites?');
      expect(fiveEn.body, '5 songs will no longer be in Favorites.');
      expect(fiveEn.checkLabel, 'Also remove 5 online songs from library');
      expect(
        fiveEn.checkSubtitle,
        '5 songs will also be removed from playlists; they stay in History.',
      );
    });

    test('toasts for check off and check on in vi and en', () {
      expect(unfavoritedToastText(vi, count: 1), 'Đã bỏ khỏi Yêu thích');
      expect(unfavoritedToastText(vi, count: 4), 'Đã bỏ 4 bài khỏi Yêu thích');
      expect(unfavoritedToastText(en, count: 1), 'Removed from Favorites');
      expect(
        unfavoritedToastText(en, count: 4),
        'Removed 4 songs from Favorites',
      );

      expect(
        unfavoritedAndRemovedToastText(
          vi,
          count: 1,
          singleTitle: 'Blinding Lights',
        ),
        'Đã bỏ “Blinding Lights” khỏi Yêu thích và thư viện',
      );
      expect(
        unfavoritedAndRemovedToastText(vi, count: 4),
        'Đã bỏ 4 bài khỏi Yêu thích và thư viện',
      );
      expect(
        unfavoritedAndRemovedToastText(
          en,
          count: 1,
          singleTitle: 'Blinding Lights',
        ),
        'Removed “Blinding Lights” from Favorites and library',
      );
      expect(
        unfavoritedAndRemovedToastText(en, count: 4),
        'Removed 4 songs from Favorites and library',
      );
    });
  });

  group('unfavoriteAndSay and favoriteAndSay with real database', () {
    late AppDatabase db;
    late ProviderContainer container;
    late int localSrc;
    late int remoteSrc;
    late TrackId local1;
    late TrackId r1;
    late TrackId r2;

    setUp(() async {
      db = openTestDb();
      addTearDown(db.close);
      container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        ],
      );
      addTearDown(container.dispose);
      localSrc = await addSource(db, name: 'Music');
      remoteSrc = await addSource(
        db,
        kind: SourceKind.plugin,
        name: 'Audius',
        root: 'audius',
      );
      local1 = TrackId(
        await addLibraryTrack(
          db,
          source: localSrc,
          locator: 'l-1.flac',
          title: 'Ocean Eyes',
          artists: ['Billie Eilish'],
          album: 'dont smile at me',
        ),
      );
      r1 = TrackId(
        await addLibraryTrack(
          db,
          source: remoteSrc,
          locator: 'r-1',
          title: 'Blinding Lights',
          artists: ['The Weeknd'],
          album: 'After Hours',
          status: TrackStatus.remote,
        ),
      );
      r2 = TrackId(
        await addLibraryTrack(
          db,
          source: remoteSrc,
          locator: 'r-2',
          title: 'Save Your Tears',
          artists: ['The Weeknd'],
          album: 'After Hours',
          status: TrackStatus.remote,
        ),
      );
      await db.customStatement(
        'UPDATE tracks SET in_library = 1, added_at = 1000 WHERE id IN (?, ?)',
        [r1.value, r2.value],
      );
    });

    for (final on in [true, false]) {
      testWidgets('favorite write error appears over the open menu, on=$on', (
        tester,
      ) async {
        if (!on) {
          await container.read(favoritesControllerProvider).setFavorite([
            local1,
          ], true);
        }
        await db.customStatement(
          "CREATE TRIGGER fail_write BEFORE ${on ? 'INSERT' : 'DELETE'} ON playlist_entries BEGIN SELECT RAISE(ABORT,'write'); END",
        );
        final root = await _pumpHost(tester, container);
        final overlay = OverlayEntry(
          builder: (_) => const Positioned.fill(
            child: KSheetToastHost(
              overBottom: true,
              child: ColoredBox(color: Colors.white),
            ),
          ),
        );
        Overlay.of(root).insert(overlay);
        await tester.pump();
        final menu = tester.element(
          find
              .descendant(
                of: find.byType(KSheetToastHost),
                matching: find.byType(ColoredBox),
              )
              .first,
        );
        await MenuActionRunner(
          container,
          root,
        ).run(MenuAction.favorite([local1], on: on), menu: menu);
        await tester.pumpAndSettle();
        expect(
          find.text(en.libraryFavoriteFailed).hitTestable(),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(KSheetToastHost),
            matching: find.text(en.libraryFavoriteFailed),
          ),
          findsOneWidget,
        );
        overlay.remove();
        overlay.dispose();
        await tester.pumpAndSettle();
      });
    }
    Future<List<TrackId>> localList() async => [
      local1,
      for (int i = 0; i < 4; i++)
        TrackId(
          await addLibraryTrack(
            db,
            source: localSrc,
            locator: 'track-$i.flac',
            title: 'Ocean Eyes $i',
          ),
        ),
    ];
    for (final mode in ['covered', 'loading', 'visible']) {
      testWidgets('bulk removal uses stored favorites while page is $mode', (
        tester,
      ) async {
        final ids = await localList();
        final favorites = container.read(favoritesControllerProvider);
        await favorites.setFavorite(ids.take(3).toList(), true);
        if (mode == 'loading') {
          container = ProviderContainer(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              playlistDetailProvider(favoritesPlaylistUid)
                  .overrideWith((ref) => const Stream.empty()),
            ],
          );
          addTearDown(container.dispose);
        }
        final ctx = await _pumpHost(tester, container);
        final page = playlistPageProvider(favoritesPlaylistUid);
        var enabled = true;
        final overlay = OverlayEntry(
          builder: (_) => TickerMode(
            enabled: enabled,
            child: Consumer(
              builder: (_, ref, _) {
                ref.watch(page);
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        Overlay.of(ctx).insert(overlay);
        addTearDown(() {
          overlay.remove();
          overlay.dispose();
        });
        await tester.pumpAndSettle();
        List<TrackId> shown() => [
          for (final entry in container.read(page).detail.requireValue!.entries)
            entry.info.id,
        ];
        if (mode == 'loading') {
          expect(container.read(page).detail.isLoading, isTrue);
        } else {
          expect(shown(), ids.take(3));
        }
        if (mode == 'covered') {
          enabled = false;
          overlay.markNeedsBuild();
          await tester.pumpAndSettle();
        }
        await favorites.setFavorite([ids[3]], true);
        await tester.pump(browseRefreshInterval);
        await tester.pumpAndSettle();
        if (mode == 'covered') expect(shown(), ids.take(3));
        if (mode == 'visible') expect(shown(), ids.take(4));
        expect(await unfavoriteAndSay(ctx, ids.sublist(1)), isTrue);
        await tester.pump(browseRefreshInterval);
        await tester.pumpAndSettle();
        expect(await _favoriteIds(db), {ids.first});
        expect(find.text(en.libraryUnfavoritedMany(3)), findsOneWidget);
        if (mode == 'visible') expect(shown(), [ids.first]);
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        await tester.pump(browseRefreshInterval);
        final stored = await container
            .read(playlistStoreProvider)
            .loadPlaylist(favoritesPlaylistUid);
        expect(stored!.entries.map((e) => e.info.id), ids.take(4));
      });
    }
    for (final undo in [true, false]) {
      testWidgets(
        'removing three middle favorites preserves order or purges entries, undo=$undo',
        (tester) async {
          final ids = await localList();
          await container
              .read(favoritesControllerProvider)
              .setFavorite(ids, true);
          final playlistId =
              (await db
                      .customSelect(
                        'SELECT id FROM playlists WHERE uid = ?',
                        variables: [Variable.withString(favoritesPlaylistUid)],
                      )
                      .getSingle())
                  .read<int>('id');
          final before = await _playlistEntries(db, playlistId);
          expect(before, hasLength(5));
          final ctx = await _pumpHost(tester, container);
          final messenger = ScaffoldMessenger.of(ctx);
          expect(await unfavoriteAndSay(ctx, ids.sublist(1, 4)), isTrue);
          await tester.pumpAndSettle();
          expect(await _favoriteIds(db), {ids.first, ids.last});
          expect(
            find.text(en.libraryUnfavoritedMany(3)).hitTestable(),
            findsOneWidget,
          );
          expect(find.text('Undo').hitTestable(), findsOneWidget);
          if (undo) {
            await tester.tap(find.text('Undo'));
          } else {
            messenger.hideCurrentSnackBar();
          }
          await tester.pumpAndSettle();
          expect(
            await _playlistEntries(db, playlistId),
            undo ? before : [before.first, before.last],
          );
        },
      );
    }
    testWidgets('mixed favorites with the library box off offer undo', (
      tester,
    ) async {
      await container.read(favoritesControllerProvider).setFavorite([
        local1,
        r1,
      ], true);
      final ctx = await _pumpHost(tester, container);
      final flow = unfavoriteAndSay(ctx, [local1, r1]);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(await flow, isTrue);
      expect(await _favoriteIds(db), isEmpty);
      expect(await _visibleIds(db), contains(r1));
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(await _favoriteIds(db), {local1, r1});
      final restored = await container
          .read(playlistStoreProvider)
          .loadPlaylist(favoritesPlaylistUid);
      expect(restored!.entries.map((entry) => entry.info.id), [local1, r1]);
    });
    testWidgets(
      'adding favorites while ids load skips the count without delaying the write',
      (tester) async {
        final pending = StreamController<Set<TrackId>>();
        addTearDown(pending.close);
        final scope = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            favoriteTrackIdsProvider.overrideWith((ref) => pending.stream),
          ],
        );
        addTearDown(scope.dispose);
        final ids = (await localList()).take(2).toList();
        await scope.read(favoritesControllerProvider).setFavorite([
          ids.first,
        ], true);
        final ctx = await _pumpHost(tester, scope);
        final action = MenuActionRunner(
          scope,
          ctx,
        ).run(MenuAction.favorite(ids, on: true));
        await tester.pumpAndSettle();
        expect(scope.read(favoriteTrackIdsProvider).isLoading, isTrue);
        expect(await _favoriteIds(db), ids.toSet());
        expect(find.text(en.playlistFavoritedAll(2, 0)), findsNothing);
        await action;
      },
    );
    for (final remote in [true, false]) {
      testWidgets(
        'favorite selection counts new tracks and prioritizes library notice, remote=$remote',
        (tester) async {
          final ids = (await localList()).take(3).toList();
          if (remote) {
            await db.customStatement(
              'UPDATE tracks SET in_library=0 WHERE id=?',
              [r1.value],
            );
            ids[2] = r1;
          }
          await container.read(favoritesControllerProvider).setFavorite([
            local1,
          ], true);
          final sub = container.listen(favoriteTrackIdsProvider, (_, _) {});
          addTearDown(sub.close);
          await tester.pump(const Duration(milliseconds: 100));
          expect(sub.read().requireValue, {local1});
          final ctx = await _pumpHost(tester, container);
          await MenuActionRunner(
            container,
            ctx,
          ).run(MenuAction.favorite(ids, on: true));
          await tester.pumpAndSettle();
          expect(
            find.text(
              remote
                  ? en.libraryFavoriteAddedWithLibrary
                  : 'Added 2 to Favorites',
            ),
            findsOneWidget,
          );
          expect(await _favoriteIds(db), ids.toSet());
        },
      );
    }
    testWidgets('local song un-favorites directly with no dialog or toast', (
      tester,
    ) async {
      await container.read(favoritesControllerProvider).setFavorite([
        local1,
      ], true);
      final ctx = await _pumpHost(tester, container);

      final result = await unfavoriteAndSay(ctx, [
        local1,
      ], singleTitle: 'Ocean Eyes');
      await tester.pumpAndSettle();

      expect(result, isTrue);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(await _favoriteIds(db), isNot(contains(local1)));
      await expectLibraryMembershipInvariant(db);
    });

    testWidgets('single remote song: Cancel writes nothing and returns false', (
      tester,
    ) async {
      await container.read(favoritesControllerProvider).setFavorite([r1], true);
      final ctx = await _pumpHost(tester, container);

      final flow = unfavoriteAndSay(ctx, [r1], singleTitle: 'Blinding Lights');
      await tester.pumpAndSettle();
      expect(find.text('Remove from Favorites?'), findsOneWidget);
      expect(find.text('Also remove from library'), findsOneWidget);
      expect(find.byType(KDestructiveButton), findsNothing);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(await flow, isFalse);
      expect(await _favoriteIds(db), contains(r1));
      expect(await _visibleIds(db), contains(r1));
      expect(find.byType(SnackBar), findsNothing);
      await expectLibraryMembershipInvariant(db);
    });

    testWidgets(
      'single remote song with check off un-favorites only, keeps library and playlists, no Undo',
      (tester) async {
        await container.read(favoritesControllerProvider).setFavorite([
          r1,
        ], true);
        final pl = await addPlaylist(db, uid: 'pl-1', name: 'Chill');
        await addEntry(db, pl, r1.value, sortKey: 'a0', uid: 'e-r1');
        final ctx = await _pumpHost(tester, container);

        final flow = unfavoriteAndSay(ctx, [
          r1,
        ], singleTitle: 'Blinding Lights');
        await tester.pumpAndSettle();
        expect(
          find.text(
            'It will also be removed from playlists, but stays in History.',
          ),
          findsOneWidget,
        );
        // Unchecked -> regular FilledButton, not destructive yet.
        expect(find.byType(KDestructiveButton), findsNothing);

        await tester.tap(find.text('Remove from favorites'));
        await tester.pumpAndSettle();

        expect(await flow, isTrue);
        expect(await _favoriteIds(db), isNot(contains(r1)));
        expect(await _visibleIds(db), contains(r1));
        expect(
          (await _playlistEntries(db, pl)).where((e) => e.deletedAt == null),
          hasLength(1),
        );
        expect(find.text('Removed from Favorites'), findsOneWidget);
        expect(find.text('Undo'), findsNothing);
        await expectLibraryMembershipInvariant(db);
      },
    );

    testWidgets(
      'single remote song with check on removes from library and playlists, Undo restores exact positions and added_at',
      (tester) async {
        await container.read(favoritesControllerProvider).setFavorite([
          r1,
        ], true);
        final pl = await addPlaylist(db, uid: 'pl-1', name: 'Chill');
        await addEntry(
          db,
          pl,
          local1.value,
          sortKey: 'a0',
          uid: 'e-loc',
          now: 1100,
        );
        await addEntry(db, pl, r1.value, sortKey: 'a1', uid: 'e-r1', now: 1200);
        await addEntry(db, pl, r2.value, sortKey: 'a2', uid: 'e-r2', now: 1300);
        container.read(librarySelectionProvider.notifier).selectAll([r1, r2]);
        final ctx = await _pumpHost(tester, container);

        final flow = unfavoriteAndSay(
          ctx,
          [r1],
          singleTitle: 'Blinding Lights',
          now: () => 5000,
        );
        await tester.pumpAndSettle();

        // Check "Also remove from library" -> confirm becomes destructive.
        await tester.tap(find.byType(SelectionRow));
        await tester.pumpAndSettle();
        expect(find.byType(KDestructiveButton), findsOneWidget);
        expect(find.text('Remove from library'), findsOneWidget);

        await tester.tap(find.byType(KDestructiveButton));
        await tester.pumpAndSettle();

        expect(await flow, isTrue);
        expect(await _favoriteIds(db), isNot(contains(r1)));
        expect(await _visibleIds(db), isNot(contains(r1)));
        expect(container.read(librarySelectionProvider).ids, [r2]);
        expect(
          find.text('Removed “Blinding Lights” from Favorites and library'),
          findsOneWidget,
        );
        expect(find.text('Undo'), findsOneWidget);
        await expectLibraryMembershipInvariant(db);

        // Tap Undo -> restores in_library, original added_at, Favorites, and exact playlist position.
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();

        expect(await _favoriteIds(db), contains(r1));
        expect(await _visibleIds(db), contains(r1));
        final row = await (db.select(
          db.tracks,
        )..where((t) => t.id.equals(r1.value))).getSingle();
        expect(row.addedAt, 1000);
        expect(
          (await _playlistEntries(db, pl))
              .where((e) => e.deletedAt == null)
              .map((e) => (e.uid, e.sortKey, e.addedAt)),
          [('e-loc', 'a0', 1100), ('e-r1', 'a1', 1200), ('e-r2', 'a2', 1300)],
        );
        await expectLibraryMembershipInvariant(db);
      },
    );

    testWidgets(
      'bulk mixed selection with check on removes online from library and un-favorites local; Undo restores both',
      (tester) async {
        await container.read(favoritesControllerProvider).setFavorite([
          local1,
          r1,
          r2,
        ], true);
        final pl = await addPlaylist(db, uid: 'pl-mix', name: 'Mix');
        await addEntry(
          db,
          pl,
          r1.value,
          sortKey: 'a0',
          uid: 'e-mix-1',
          now: 1200,
        );
        final ctx = await _pumpHost(tester, container);

        final flow = unfavoriteAndSay(ctx, [local1, r1, r2], now: () => 6000);
        await tester.pumpAndSettle();
        expect(find.text('Remove 3 songs from Favorites?'), findsOneWidget);
        expect(
          find.text('Also remove 2 online songs from library'),
          findsOneWidget,
        );
        expect(
          find.text(
            '1 song will also be removed from playlists; it stays in History.',
          ),
          findsOneWidget,
        );

        await tester.tap(find.byType(SelectionRow));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(KDestructiveButton));
        await tester.pumpAndSettle();

        expect(await flow, isTrue);
        expect(await _favoriteIds(db), isEmpty);
        expect(await _visibleIds(db), [local1]);
        expect(
          find.text('Removed 3 songs from Favorites and library'),
          findsOneWidget,
        );
        await expectLibraryMembershipInvariant(db);

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();

        expect(await _favoriteIds(db), {local1, r1, r2});
        final restored = await container
            .read(playlistStoreProvider)
            .loadPlaylist(favoritesPlaylistUid);
        expect(restored!.entries.map((entry) => entry.info.id), [
          local1,
          r1,
          r2,
        ]);
        expect(await _visibleIds(db), containsAll([local1, r1, r2]));
        expect(
          (await _playlistEntries(db, pl))
              .where((e) => e.deletedAt == null)
              .map((e) => (e.uid, e.sortKey, e.addedAt)),
          [('e-mix-1', 'a0', 1200)],
        );
        await expectLibraryMembershipInvariant(db);
      },
    );

    testWidgets('closing mixed removal commits both favorite entries', (
      tester,
    ) async {
      final ids = [local1, r1];
      await container.read(favoritesControllerProvider).setFavorite(ids, true);
      final ctx = await _pumpHost(tester, container);
      final flow = unfavoriteAndSay(ctx, ids);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SelectionRow));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove from library'));
      await tester.pumpAndSettle();
      expect(await flow, isTrue);
      for (final id in ids) {
        expect(
          (await _favoriteEntriesForTrack(db, id)).single.deletedAt,
          isNotNull,
        );
      }
      ScaffoldMessenger.of(ctx).hideCurrentSnackBar();
      await tester.pumpAndSettle();
      for (final id in ids) {
        expect(await _favoriteEntriesForTrack(db, id), isEmpty);
      }
    });

    testWidgets(
      'closing SnackBar without Undo commits remote removal tombstones',
      (tester) async {
        await container.read(favoritesControllerProvider).setFavorite([
          r1,
        ], true);
        final pl = await addPlaylist(db, uid: 'pl-c', name: 'Commit');
        await addEntry(db, pl, r1.value, sortKey: 'a0', uid: 'e-c1');
        final ctx = await _pumpHost(tester, container);

        final flow = unfavoriteAndSay(
          ctx,
          [r1],
          singleTitle: 'Blinding Lights',
          now: () => 5000,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(SelectionRow));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(KDestructiveButton));
        await tester.pumpAndSettle();
        await flow;

        // Tombstone exists while SnackBar is up.
        expect(await _playlistEntries(db, pl), hasLength(1));
        ScaffoldMessenger.of(ctx).hideCurrentSnackBar();
        await tester.pumpAndSettle();

        expect(await _playlistEntries(db, pl), isEmpty);
        await expectLibraryMembershipInvariant(db);
      },
    );

    testWidgets(
      'second copy added to the same playlist while un-heart dialog is open asks again before removing',
      (tester) async {
        await container.read(favoritesControllerProvider).setFavorite([
          r1,
        ], true);
        final pl = await addPlaylist(db, uid: 'pl-dup', name: 'Chill');
        await addEntry(
          db,
          pl,
          r1.value,
          sortKey: 'a0',
          uid: 'e-dup-1',
          now: 1200,
        );
        final ctx = await _pumpHost(tester, container);

        final flow = unfavoriteAndSay(
          ctx,
          [r1],
          singleTitle: 'Blinding Lights',
          now: () => 5000,
        );
        await tester.pumpAndSettle();

        // Add a second copy to the SAME playlist while the dialog is open.
        await addEntry(
          db,
          pl,
          r1.value,
          sortKey: 'a1',
          uid: 'e-dup-2',
          now: 1500,
        );

        await tester.tap(find.byType(SelectionRow));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(KDestructiveButton));
        await tester.pumpAndSettle();

        // Must NOT write; must re-open the dialog with fresh impact.
        expect(find.text('Remove from Favorites?'), findsOneWidget);
        expect(await _visibleIds(db), contains(r1));
        expect(await _favoriteIds(db), contains(r1));
        expect(
          (await _playlistEntries(
            db,
            pl,
          )).where((e) => e.deletedAt == null).map((e) => e.uid),
          ['e-dup-1', 'e-dup-2'],
        );

        // Confirm again with check ON -> removes both copies; Undo restores both.
        await tester.tap(find.byType(SelectionRow));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(KDestructiveButton));
        await tester.pumpAndSettle();
        expect(await flow, isTrue);

        expect(await _visibleIds(db), isNot(contains(r1)));
        expect(
          (await _playlistEntries(db, pl)).where((e) => e.deletedAt == null),
          isEmpty,
        );
        await expectLibraryMembershipInvariant(db);

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(
          (await _playlistEntries(db, pl))
              .where((e) => e.deletedAt == null)
              .map((e) => (e.uid, e.sortKey, e.addedAt)),
          [('e-dup-1', 'a0', 1200), ('e-dup-2', 'a1', 1500)],
        );
        await expectLibraryMembershipInvariant(db);
      },
    );

    testWidgets(
      'check-on removal takes timestamp after confirm so GC after a long dialog does not break Undo',
      (tester) async {
        await container.read(favoritesControllerProvider).setFavorite([
          r1,
        ], true);
        final pl = await addPlaylist(db, uid: 'pl-long', name: 'Long');
        await addEntry(
          db,
          pl,
          r1.value,
          sortKey: 'a0',
          uid: 'e-long',
          now: 1400,
        );
        var clock = 3000;
        final ctx = await _pumpHost(tester, container);

        final flow = unfavoriteAndSay(
          ctx,
          [r1],
          singleTitle: 'Blinding Lights',
          now: () => clock,
        );
        await tester.pumpAndSettle();

        // Dialog stays open for 2 hours before confirmation.
        clock += 2 * removedEntryGraceMs;
        await tester.tap(find.byType(SelectionRow));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(KDestructiveButton));
        await tester.pumpAndSettle();
        expect(await flow, isTrue);

        final purged = await purgeRemovedPlaylistEntries(
          db,
          before: clock - removedEntryGraceMs,
        );
        expect(purged, 0);

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(await _visibleIds(db), contains(r1));
        expect(
          (await _playlistEntries(
            db,
            pl,
          )).where((e) => e.deletedAt == null).map((e) => (e.uid, e.addedAt)),
          [('e-long', 1400)],
        );
        await expectLibraryMembershipInvariant(db);
      },
    );

    testWidgets(
      'rolls back remote removal when unfavoriting local tracks fails',
      (tester) async {
        await container.read(favoritesControllerProvider).setFavorite([
          r1,
          local1,
        ], true);
        await db.customStatement(
          'CREATE TRIGGER fail_local BEFORE UPDATE OF deleted_at ON playlist_entries '
          'WHEN OLD.track_id = ${local1.value} AND NEW.deleted_at IS NOT NULL '
          "BEGIN SELECT RAISE(ABORT, 'write'); END",
        );
        final ctx = await _pumpHost(tester, container);

        final flow = unfavoriteAndSay(ctx, [local1, r1], now: () => 5000);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(SelectionRow));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Remove from library'));
        await tester.pumpAndSettle();

        expect(await flow, isFalse);
        expect(find.text('Could not change favorites'), findsOneWidget);
        // Remote song was restored back into Library & Favorites.
        expect(await _visibleIds(db), contains(r1));
        expect(await _favoriteIds(db), contains(r1));
        expect(await _favoriteIds(db), contains(local1));
        await expectLibraryMembershipInvariant(db);
      },
    );

    testWidgets(
      'un-heart dialog at text scale 2.0 stacks buttons vertically without overflow',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(360, 640);
        addTearDown(tester.view.reset);

        await container.read(favoritesControllerProvider).setFavorite([
          r1,
        ], true);
        final pl = await addPlaylist(db, uid: 'pl-scale', name: 'Scale');
        await addEntry(db, pl, r1.value, sortKey: 'a0', uid: 'e-scale');
        final ctx = await _pumpHost(
          tester,
          container,
          locale: const Locale('vi'),
          textScale: 2.0,
        );

        final flow = unfavoriteAndSay(ctx, [
          r1,
        ], singleTitle: 'Blinding Lights');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final cancelBox = tester.getRect(find.byType(TextButton));
        final confirmBox = tester.getRect(find.byType(FilledButton));
        expect(confirmBox.top, greaterThan(cancelBox.top));

        await tester.tap(find.byType(TextButton));
        await tester.pumpAndSettle();
        expect(await flow, isFalse);
      },
    );

    testWidgets(
      'favoriteAndSay shows library toast only when a remote song was not yet in library',
      (tester) async {
        final rOut = TrackId(
          await addLibraryTrack(
            db,
            source: remoteSrc,
            locator: 'r-out',
            title: 'Starboy',
            artists: ['The Weeknd'],
            status: TrackStatus.remote,
          ),
        );
        final ctx = await _pumpHost(
          tester,
          container,
          locale: const Locale('vi'),
        );

        // Remote song outside Library -> adds to Favorites + Library with toast.
        expect(await favoriteAndSay(ctx, [rOut]), isTrue);
        await tester.pumpAndSettle();
        expect(find.text('Đã thêm vào Yêu thích và Thư viện'), findsOneWidget);
        expect(await _visibleIds(db), contains(rOut));
        expect(await _favoriteIds(db), contains(rOut));

        // Dismiss toast; remote song ALREADY in Library -> no toast.
        ScaffoldMessenger.of(ctx).hideCurrentSnackBar();
        await tester.pumpAndSettle();
        expect(await favoriteAndSay(ctx, [r1]), isTrue);
        await tester.pumpAndSettle();
        expect(find.byType(SnackBar), findsNothing);

        // Local song -> no toast.
        expect(await favoriteAndSay(ctx, [local1]), isTrue);
        await tester.pumpAndSettle();
        expect(find.byType(SnackBar), findsNothing);

        // Already in Library with fallbackToast -> shows fallbackToast.
        expect(
          await favoriteAndSay(ctx, [
            r2,
          ], fallbackToast: 'Đã thêm vào Yêu thích'),
          isTrue,
        );
        await tester.pumpAndSettle();
        expect(find.text('Đã thêm vào Yêu thích'), findsOneWidget);
      },
    );

    testWidgets(
      'bulk stale snapshot [1 local, 2, 3] with only {2, 3} favorited: toast counts 2 and Undo restores only {2, 3}',
      (tester) async {
        // local1 is NOT favorited; only r1 and r2 are favorited.
        await container.read(favoritesControllerProvider).setFavorite([
          r1,
          r2,
        ], true);
        final ctx = await _pumpHost(tester, container);

        final flow = unfavoriteAndSay(ctx, [local1, r1, r2], now: () => 6000);
        await tester.pumpAndSettle();

        await tester.tap(find.byType(SelectionRow));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Remove from library'));
        await tester.pumpAndSettle();

        expect(await flow, isTrue);
        expect(await _favoriteIds(db), isEmpty);
        expect(await _visibleIds(db), [local1]);
        expect(
          find.text('Removed 2 songs from Favorites and library'),
          findsOneWidget,
        );
        await expectLibraryMembershipInvariant(db);

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();

        expect(await _favoriteIds(db), {r1, r2});
        expect(await _visibleIds(db), containsAll([local1, r1, r2]));
        await expectLibraryMembershipInvariant(db);
      },
    );

    Future<
      ({
        BuildContext ctx,
        ProviderContainer container,
        int playlistId,
        TrackInfo r1Info,
      })
    >
    pumpOverlayScenario(
      WidgetTester tester, {
      Locale locale = const Locale('en'),
      bool usePullPage = false,
    }) async {
      tester.view.physicalSize = const Size(500, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await container.read(favoritesControllerProvider).setFavorite([r1], true);
      final pl = await addPlaylist(db, uid: 'pl-info', name: 'Chill');
      await addEntry(
        db,
        pl,
        local1.value,
        sortKey: 'a0',
        uid: 'e-loc',
        now: 1100,
      );
      await addEntry(db, pl, r1.value, sortKey: 'a1', uid: 'e-r1', now: 1200);
      await addEntry(db, pl, r2.value, sortKey: 'a2', uid: 'e-r2', now: 1300);

      final c = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          fileManagerProvider.overrideWithValue(FakeFileManager()),
          extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
          remoteSourcesProvider.overrideWithValue(
            RemoteSources({
              'audius': const RemoteSourceEntry(
                name: 'Audius',
                live: true,
                account: null,
                locked: false,
              ),
            }),
          ),
        ],
      );
      addTearDown(c.dispose);
      final favSub = c.listen(favoriteTrackIdsProvider, (_, _) {});
      addTearDown(favSub.close);

      late BuildContext pageCtx;
      if (usePullPage) {
        final router = GoRouter(
          initialLocation: '/pull',
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => const Scaffold(body: Text('Library Home')),
              routes: [
                GoRoute(
                  path: 'pull',
                  pageBuilder: (_, state) => KPullPage<void>(
                    key: state.pageKey,
                    child: Scaffold(
                      body: Builder(
                        builder: (inner) {
                          pageCtx = inner;
                          return const Text('Pull Page');
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: c,
            child: MaterialApp.router(
              routerConfig: router,
              theme: buildHilodyTheme(brightness: Brightness.light),
              locale: locale,
              localizationsDelegates: [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
            ),
          ),
        );
        await tester.pumpAndSettle();
      } else {
        late BuildContext rootCtx;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: c,
            child: MaterialApp(
              theme: buildHilodyTheme(brightness: Brightness.light),
              locale: locale,
              localizationsDelegates: [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Builder(
                  builder: (context) {
                    rootCtx = context;
                    return const Text('Library Home');
                  },
                ),
              ),
            ),
          ),
        );

        // Push a detail page so tests also prove overlay popping never pops the
        // current page itself.
        unawaited(
          Navigator.of(rootCtx).push<void>(
            MaterialPageRoute<void>(
              builder: (context) => Scaffold(
                body: Builder(
                  builder: (inner) {
                    pageCtx = inner;
                    return const Text('Library Detail Page');
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      final r1Info = TrackInfo(
        id: r1,
        title: 'Blinding Lights',
        status: TrackAvailability.remote,
        relPath: 'r1',
        artist: 'The Weeknd',
        remote: RemoteTrackInfo(
          sourceId: remoteSrc,
          installId: 'audius',
          locator: 'r1',
        ),
      );
      return (ctx: pageCtx, container: c, playlistId: pl, r1Info: r1Info);
    }

    testWidgets(
      'Song info -> more menu -> Remove from favorites closes overlays, leaves Undo hit-testable, and Undo restores all data',
      (tester) async {
        final s = await pumpOverlayScenario(tester);

        final info = openSongInfo(s.ctx, s.r1Info);
        await tester.pumpAndSettle();
        expect(find.byType(KOverlayPageScope), findsOneWidget);

        await tester.tap(find.byType(SongInfoMoreButton));
        await tester.pumpAndSettle();
        await tester.tap(bySheetIconButton('Remove from favorites'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(SelectionRow));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(KDestructiveButton));
        await tester.pumpAndSettle();

        expect(find.byType(KOverlayPageScope), findsNothing);
        expect(find.text('Library Detail Page'), findsOneWidget);
        await info;
        expect(await _favoriteIds(db), isNot(contains(r1)));
        expect(await _visibleIds(db), isNot(contains(r1)));
        expect(find.text('Undo').hitTestable(), findsOneWidget);

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();

        expect(await _favoriteIds(db), contains(r1));
        expect(await _visibleIds(db), contains(r1));
        final row = await (db.select(
          db.tracks,
        )..where((t) => t.id.equals(r1.value))).getSingle();
        expect(row.addedAt, 1000);
        expect(
          (await _playlistEntries(db, s.playlistId))
              .where((e) => e.deletedAt == null)
              .map((e) => (e.uid, e.sortKey, e.addedAt)),
          [('e-loc', 'a0', 1100), ('e-r1', 'a1', 1200), ('e-r2', 'a2', 1300)],
        );
        await expectLibraryMembershipInvariant(db);
      },
    );

    testWidgets(
      'menu -> Song info -> heart closes both overlays, leaves Undo hit-testable, and Undo restores all data',
      (tester) async {
        final s = await pumpOverlayScenario(tester);

        // Open song menu, then open Song Info over it via the header.
        final menu = openSongMenu(s.ctx, s.r1Info);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Blinding Lights'));
        await tester.pumpAndSettle();
        expect(find.byType(KOverlayPageScope), findsOneWidget);
        final favChip = find.widgetWithText(KChip, en.libraryInfoFavoriteOn);
        expect(favChip, findsOneWidget);

        // 1) Cancel writes nothing and leaves Song Info open.
        await tester.tap(favChip);
        await tester.pumpAndSettle();
        expect(find.text('Remove from Favorites?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(await _favoriteIds(db), contains(r1));
        expect(await _visibleIds(db), contains(r1));
        expect(find.byType(KOverlayPageScope), findsOneWidget);

        // 2) Check OFF un-favorites, keeps in Library, and leaves Song Info open.
        await tester.tap(favChip);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(FilledButton));
        await tester.pumpAndSettle();
        expect(await _favoriteIds(db), isNot(contains(r1)));
        expect(await _visibleIds(db), contains(r1));
        expect(find.byType(KOverlayPageScope), findsOneWidget);
        expect(
          find.text('Removed from Favorites').hitTestable(),
          findsOneWidget,
        );

        // Re-favorite from Song Info (keeps Song Info open).
        final favOffChip = find.widgetWithText(
          KChip,
          en.libraryInfoFavoriteOff,
        );
        expect(favOffChip, findsOneWidget);
        await tester.tap(favOffChip);
        await tester.pumpAndSettle();
        expect(await _favoriteIds(db), contains(r1));
        expect(find.byType(KOverlayPageScope), findsOneWidget);

        // 3) Confirm with box ON: both Song Info and the menu below close, the
        // page stays, and Undo is hit-testable without closing anything by hand.
        await tester.tap(favChip);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(SelectionRow));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(KDestructiveButton));
        await tester.pumpAndSettle();

        expect(find.byType(KOverlayPageScope), findsNothing);
        expect(find.byType(BottomSheet), findsNothing);
        expect(bySheetIconButton('Remove from favorites'), findsNothing);
        expect(find.text('Remove from library'), findsNothing);
        expect(find.text('Library Detail Page'), findsOneWidget);
        await menu;
        expect(await _favoriteIds(db), isNot(contains(r1)));
        expect(await _visibleIds(db), isNot(contains(r1)));
        expect(find.text('Undo').hitTestable(), findsOneWidget);

        // Tapping Undo restores heart, membership, and all playlist entries.
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();

        expect(await _favoriteIds(db), contains(r1));
        expect(await _visibleIds(db), contains(r1));
        final row = await (db.select(
          db.tracks,
        )..where((t) => t.id.equals(r1.value))).getSingle();
        expect(row.addedAt, 1000);
        expect(
          (await _playlistEntries(db, s.playlistId))
              .where((e) => e.deletedAt == null)
              .map((e) => (e.uid, e.sortKey, e.addedAt)),
          [('e-loc', 'a0', 1100), ('e-r1', 'a1', 1200), ('e-r2', 'a2', 1300)],
        );
        await expectLibraryMembershipInvariant(db);
      },
    );

    testWidgets(
      'Song info -> more menu -> Remove from favorites commits Favorites and playlist tombstones when SnackBar closes without Undo',
      (tester) async {
        final s = await pumpOverlayScenario(tester);

        final info = openSongInfo(s.ctx, s.r1Info);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(SongInfoMoreButton));
        await tester.pumpAndSettle();
        await tester.tap(bySheetIconButton('Remove from favorites'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(SelectionRow));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(KDestructiveButton));
        await tester.pumpAndSettle();

        expect(find.byType(KOverlayPageScope), findsNothing);
        expect(find.text('Library Detail Page'), findsOneWidget);
        await info;
        expect(find.text('Undo').hitTestable(), findsOneWidget);

        // Tombstones exist while the Undo SnackBar is still open.
        final favBefore = await _favoriteEntriesForTrack(db, r1);
        expect(favBefore, hasLength(1));
        expect(favBefore.single.deletedAt, isNotNull);
        final chillBefore = await _playlistEntries(db, s.playlistId);
        expect(
          chillBefore.where((e) => e.uid == 'e-r1').single.deletedAt,
          isNotNull,
        );

        // Let the SnackBar time out without tapping Undo -> tombstones commit.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        expect(find.text('Undo'), findsNothing);
        expect(await _favoriteEntriesForTrack(db, r1), isEmpty);
        expect(
          (await _playlistEntries(
            db,
            s.playlistId,
          )).map((e) => (e.uid, e.deletedAt)),
          [('e-loc', null), ('e-r2', null)],
        );
        final row = await (db.select(
          db.tracks,
        )..where((t) => t.id.equals(r1.value))).getSingle();
        expect(row.inLibrary, 0);
        await expectLibraryMembershipInvariant(db);
      },
    );

    testWidgets(
      'Song info -> un-heart with box unchecked shows hit-testable check-off toast while Song info stays open',
      (tester) async {
        final s = await pumpOverlayScenario(tester);

        final info = openSongInfo(s.ctx, s.r1Info);
        await tester.pumpAndSettle();
        expect(find.byType(KOverlayPageScope), findsOneWidget);

        await tester.tap(find.widgetWithText(KChip, en.libraryInfoFavoriteOn));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(FilledButton));
        await tester.pumpAndSettle();

        expect(find.byType(KOverlayPageScope), findsOneWidget);
        expect(
          find.text('Removed from Favorites').hitTestable(),
          findsOneWidget,
        );
        expect(find.text('Undo'), findsNothing);
        expect(await _favoriteIds(db), isNot(contains(r1)));
        expect(await _visibleIds(db), contains(r1));
        expect(
          (await _playlistEntries(
            db,
            s.playlistId,
          )).where((e) => e.deletedAt == null),
          hasLength(3),
        );
        await expectLibraryMembershipInvariant(db);

        Navigator.of(s.ctx, rootNavigator: true).pop();
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 10));
        await info;
      },
    );

    testWidgets(
      'Song info -> write failure shows hit-testable failure toast while Song info stays open and leaves data unchanged',
      (tester) async {
        final s = await pumpOverlayScenario(tester);

        final info = openSongInfo(s.ctx, s.r1Info);
        await tester.pumpAndSettle();
        expect(find.byType(KOverlayPageScope), findsOneWidget);

        await db.customStatement(
          'CREATE TRIGGER fail_tracks_update '
          'BEFORE UPDATE ON tracks '
          "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
        );

        // Check ON -> removeRemoteConfirmed fails on UPDATE tracks.
        await tester.tap(find.widgetWithText(KChip, en.libraryInfoFavoriteOn));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(SelectionRow));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(KDestructiveButton));
        await tester.pumpAndSettle();

        expect(find.byType(KOverlayPageScope), findsOneWidget);
        expect(
          find.text(en.libraryFavoriteFailed).hitTestable(),
          findsOneWidget,
        );
        expect(await _favoriteIds(db), contains(r1));
        expect(await _visibleIds(db), contains(r1));
        expect(
          (await _playlistEntries(db, s.playlistId))
              .where((e) => e.deletedAt == null)
              .map((e) => (e.uid, e.sortKey, e.addedAt)),
          [('e-loc', 'a0', 1100), ('e-r1', 'a1', 1200), ('e-r2', 'a2', 1300)],
        );
        await expectLibraryMembershipInvariant(db);

        // Let the first toast close, then fail check-off write via trigger.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        expect(find.text(en.libraryFavoriteFailed), findsNothing);

        await db.customStatement('DROP TRIGGER fail_tracks_update');
        await db.customStatement(
          'CREATE TRIGGER fail_entries_delete '
          'BEFORE DELETE ON playlist_entries '
          "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
        );

        await tester.tap(find.widgetWithText(KChip, en.libraryInfoFavoriteOn));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(FilledButton));
        await tester.pumpAndSettle();

        expect(find.byType(KOverlayPageScope), findsOneWidget);
        expect(
          find.text(en.libraryFavoriteFailed).hitTestable(),
          findsOneWidget,
        );
        expect(await _favoriteIds(db), contains(r1));
        expect(await _visibleIds(db), contains(r1));
        await expectLibraryMembershipInvariant(db);

        // Also verify adding heart failure via INSERT trigger while Song info
        // stays open (un-heart first with triggers dropped, then reject INSERT).
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await db.customStatement('DROP TRIGGER fail_entries_delete');

        await tester.tap(find.widgetWithText(KChip, en.libraryInfoFavoriteOn));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(FilledButton));
        await tester.pumpAndSettle();
        expect(await _favoriteIds(db), isNot(contains(r1)));
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        await db.customStatement(
          'CREATE TRIGGER fail_entries_insert '
          'BEFORE INSERT ON playlist_entries '
          "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
        );

        await tester.tap(find.widgetWithText(KChip, en.libraryInfoFavoriteOff));
        await tester.pumpAndSettle();

        expect(find.byType(KOverlayPageScope), findsOneWidget);
        expect(
          find.text(en.libraryFavoriteFailed).hitTestable(),
          findsOneWidget,
        );
        expect(await _favoriteIds(db), isNot(contains(r1)));
        expect(await _visibleIds(db), contains(r1));
        await expectLibraryMembershipInvariant(db);

        await db.customStatement('DROP TRIGGER fail_entries_insert');
        Navigator.of(s.ctx, rootNavigator: true).pop();
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 10));
        await info;
      },
    );

    testWidgets(
      'Song info -> adding heart to an online song outside the library shows hit-testable library toast while Song info stays open',
      (tester) async {
        final rOut = TrackId(
          await addLibraryTrack(
            db,
            source: remoteSrc,
            locator: 'r-out',
            title: 'Starboy',
            artists: ['The Weeknd'],
            album: 'Starboy',
            status: TrackStatus.remote,
          ),
        );
        final rOutInfo = TrackInfo(
          id: rOut,
          title: 'Starboy',
          status: TrackAvailability.remote,
          relPath: 'r-out',
          artist: 'The Weeknd',
          remote: RemoteTrackInfo(
            sourceId: remoteSrc,
            installId: 'audius',
            locator: 'r-out',
          ),
        );
        final s = await pumpOverlayScenario(tester, locale: const Locale('vi'));

        final info = openSongInfo(s.ctx, rOutInfo);
        await tester.pumpAndSettle();
        expect(find.byType(KOverlayPageScope), findsOneWidget);

        await tester.tap(find.widgetWithText(KChip, vi.libraryInfoFavoriteOff));
        await tester.pumpAndSettle();

        expect(find.byType(KOverlayPageScope), findsOneWidget);
        expect(
          find.text('Đã thêm vào Yêu thích và Thư viện').hitTestable(),
          findsOneWidget,
        );
        expect(await _favoriteIds(db), contains(rOut));
        expect(await _visibleIds(db), contains(rOut));
        await expectLibraryMembershipInvariant(db);

        Navigator.of(s.ctx, rootNavigator: true).pop();
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 10));
        await info;
      },
    );

    testWidgets(
      'confirmAndRemoveRemoteFavorite closes overlays above the page and shows hit-testable Undo',
      (tester) async {
        final s = await pumpOverlayScenario(tester);

        final info = openSongInfo(s.ctx, s.r1Info);
        await tester.pumpAndSettle();
        expect(find.byType(KOverlayPageScope), findsOneWidget);

        final flow = confirmAndRemoveRemoteFavorite(
          s.ctx,
          r1,
          title: 'Blinding Lights',
          now: () => 5000,
          container: s.container,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(SelectionRow));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(KDestructiveButton));
        await tester.pumpAndSettle();

        expect(await flow, RemoteUnfavoriteOutcome.removedFromLibrary);
        expect(find.byType(KOverlayPageScope), findsNothing);
        expect(find.text('Library Detail Page'), findsOneWidget);
        await info;
        expect(await _favoriteIds(db), isNot(contains(r1)));
        expect(await _visibleIds(db), isNot(contains(r1)));
        expect(find.text('Undo').hitTestable(), findsOneWidget);

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();

        expect(await _favoriteIds(db), contains(r1));
        expect(await _visibleIds(db), contains(r1));
        expect(
          (await _playlistEntries(db, s.playlistId))
              .where((e) => e.deletedAt == null)
              .map((e) => (e.uid, e.sortKey, e.addedAt)),
          [('e-loc', 'a0', 1100), ('e-r1', 'a1', 1200), ('e-r2', 'a2', 1300)],
        );
        await expectLibraryMembershipInvariant(db);
      },
    );

    testWidgets(
      'confirmed removal closes overlays above a page-backed KPullPage while keeping the KPullPage open',
      (tester) async {
        final s = await pumpOverlayScenario(tester, usePullPage: true);
        expect(find.text('Pull Page').hitTestable(), findsOneWidget);

        final info = openSongInfo(s.ctx, s.r1Info);
        await tester.pumpAndSettle();
        expect(find.byType(KOverlayPageScope), findsOneWidget);

        await tester.tap(find.widgetWithText(KChip, en.libraryInfoFavoriteOn));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(SelectionRow));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(KDestructiveButton));
        await tester.pumpAndSettle();

        expect(find.byType(KOverlayPageScope), findsNothing);
        await info;
        await tester.pump(const Duration(milliseconds: 10));
        expect(find.text('Pull Page').hitTestable(), findsOneWidget);
        expect(find.text('Library Home').hitTestable(), findsNothing);
        expect(find.text('Undo').hitTestable(), findsOneWidget);
        expect(await _favoriteIds(db), isNot(contains(r1)));
        expect(await _visibleIds(db), isNot(contains(r1)));

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();

        expect(find.text('Pull Page').hitTestable(), findsOneWidget);
        expect(await _favoriteIds(db), contains(r1));
        expect(await _visibleIds(db), contains(r1));
        await expectLibraryMembershipInvariant(db);
      },
    );

    testWidgets(
      'unfavoriteAndSay and confirmAndRemoveRemoteFavorite show saved-album clause',
      (tester) async {
        final remoteSourceUid =
            (await db
                    .customSelect(
                      'SELECT uid FROM sources WHERE id = ?',
                      variables: [Variable.withInt(remoteSrc)],
                    )
                    .getSingle())
                .read<String>('uid');
        await saveItemWrite(
          db,
          sourceId: remoteSrc,
          sourceUid: remoteSourceUid,
          kind: SavedItemKind.album,
          remoteId: 'alb-ah',
          snapshot: const SavedItemSnapshot(
            title: 'After Hours',
            artistLine: 'The Weeknd',
            trackCount: 2,
            capped: false,
          ),
          ids: [r1, r2],
          complete: true,
          capped: false,
          now: 2000,
          createIfMissing: true,
        );
        await container.read(favoritesControllerProvider).setFavorite([
          r1,
          r2,
        ], true);

        final ctx = await _pumpHost(
          tester,
          container,
          locale: const Locale('vi'),
        );

        // 1) Single song in saved album only (no playlist): standalone saved sentence, NOT destructive.
        final f1 = unfavoriteAndSay(ctx, [r1], singleTitle: 'Blinding Lights');
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Bài cũng rời album / playlist đã lưu và không tự thêm lại.',
          ),
          findsOneWidget,
        );
        await tester.tap(find.byType(SelectionRow));
        await tester.pumpAndSettle();
        expect(find.byType(KDestructiveButton), findsNothing);
        await tester.tap(find.text('Huỷ'));
        await tester.pumpAndSettle();
        expect(await f1, isFalse);

        // 2) Add r1 to a playlist: merged sentence (never two "Bài cũng…"), destructive when checked.
        final pl = await addPlaylist(db, uid: 'pl-saved', name: 'Chill');
        await addEntry(db, pl, r1.value, sortKey: 'a0', uid: 'e-s-1');

        final f2 = unfavoriteAndSay(ctx, [r1], singleTitle: 'Blinding Lights');
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Bài cũng bị bỏ khỏi playlist, nhưng vẫn còn trong Lịch sử, và rời album / playlist đã lưu (không tự thêm lại).',
          ),
          findsOneWidget,
        );
        await tester.tap(find.byType(SelectionRow));
        await tester.pumpAndSettle();
        expect(find.byType(KDestructiveButton), findsOneWidget);
        await tester.tap(find.text('Huỷ'));
        await tester.pumpAndSettle();
        expect(await f2, isFalse);

        // 3) Bulk unfavorite with r1 (playlist + saved) and r2 (saved only): merged many sentence.
        final f3 = unfavoriteAndSay(ctx, [r1, r2]);
        await tester.pumpAndSettle();
        expect(
          find.text(
            '1 bài cũng bị bỏ khỏi playlist; các bài vẫn còn trong Lịch sử, và 2 bài rời album / playlist đã lưu (không tự thêm lại).',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Huỷ'));
        await tester.pumpAndSettle();
        expect(await f3, isFalse);

        // 4) Favorites page single removal (confirmAndRemoveRemoteFavorite) also shows merged sentence.
        final f4 = confirmAndRemoveRemoteFavorite(
          ctx,
          r1,
          title: 'Blinding Lights',
          container: container,
        );
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Bài cũng bị bỏ khỏi playlist, nhưng vẫn còn trong Lịch sử, và rời album / playlist đã lưu (không tự thêm lại).',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Huỷ'));
        await tester.pumpAndSettle();
        expect(await f4, RemoteUnfavoriteOutcome.cancelled);
      },
    );
  });
}
