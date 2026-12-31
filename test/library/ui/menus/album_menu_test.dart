import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/browse/song_ids_query.dart';
import 'package:hilody/src/library/data/membership/membership_repository.dart';
import 'package:hilody/src/library/domain/browse/browse_items.dart';
import 'package:hilody/src/library/domain/browse/list_sort.dart';
import 'package:hilody/src/library/domain/browse/menu_targets.dart';
import 'package:hilody/src/library/domain/browse/song_scope.dart';
import 'package:hilody/src/library/domain/browse/sort_order.dart';
import 'package:hilody/src/library/domain/membership/library_membership.dart';
import 'package:hilody/src/library/domain/playlists/playlist_models.dart';
import 'package:hilody/src/library/state/membership/membership_providers.dart';
import 'package:hilody/src/library/ui/library_locations.dart';
import 'package:hilody/src/library/ui/menus/album_menu.dart';
import 'package:hilody/src/library/ui/menus/ask_ai_entry.dart';
import 'package:hilody/src/library/ui/menus/menu_loaders.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/library/ui/menus/open_menu.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_ui/hilody_ui.dart' show KIcons, buildHilodyTheme;
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../support/memory_settings_store.dart';
import '../../browse/support/library_fixture.dart';
import '../membership/membership_invariant.dart';
import 'menu_fixtures.dart';

class _Entry extends Fake implements AskAiEntry {}

MenuSpec _menu({
  bool cloud = false,
  MenuOrigin origin = const MenuOrigin.list(),
  List<int> folders = const [3],
  int tracks = 3,
  bool canReveal = true,
  List<ArtistRef> owners = const [],
  bool isVa = false,
  SongKinds? kinds,
}) {
  final base = albumSummary('Blue', 'Miles', tracks: 3);
  final album = isVa
      ? AlbumSummary(
          key: base.key,
          title: base.title,
          artist: null,
          isVa: true,
          year: base.year,
          trackCount: base.trackCount,
          durationMs: base.durationMs,
          coverKey: base.coverKey,
          addedAt: base.addedAt,
        )
      : base;
  return buildAlbumMenu(
    AlbumMenuData(
      album: album,
      key: albumKeyOf('Blue', 'Miles'),
      owners: owners,
      keep: [
        if (cloud)
          for (final name in ['Keep', 'Release'])
            MenuItemSpec(
              MenuItemId.keepOffline,
              icon: KIcons.heart,
              title: name,
            ),
      ],
      ids: trackIds(tracks),
      folders: [for (final n in folders) folderRef('Dir$n', songs: n)],
      kinds: kinds ?? (local: tracks, remote: 0),
    ),
    origin,
    cloud
        ? MenuEnv(
            l10n: l10n,
            canReveal: canReveal,
            pathOf: (_) => null,
            askAi: _Entry(),
          )
        : env(canReveal: canReveal),
  );
}

void main() {
  test('two cloud keep actions leave five primary rows', () {
    final spec = _menu(cloud: true, kinds: (local: 0, remote: 3));
    expect(rowIds(spec.groups), <MenuItemId>[
      .play,
      .shuffle,
      .ai,
      .goTo,
      .edit,
    ]);
    expect(rowIds(spec.advanced), <MenuItemId>[
      .keepOffline,
      .keepOffline,
      .copy,
      .libraryRemove,
    ]);
  });
  test('the header has the edit-cover button, also on the album page', () {
    for (final origin in [const MenuOrigin.list(), const MenuOrigin.own()]) {
      expect(_menu(origin: origin).header.action?.tooltip, 'Edit album cover');
    }
  });

  test('add to playlist takes the album ids and says where they come from', () {
    final spec = _menu();
    expect(
      spec.actionBar!.playlistAction,
      MenuAction.addToPlaylist(
        AddToPlaylistRequest(tracks: trackIds(3), sourceLabel: 'from Blue'),
      ),
    );
  });

  test('add to playlist is disabled for an album without tracks', () {
    final spec = _menu(tracks: 0);
    for (final id in [MenuItemId.play, MenuItemId.shuffle]) {
      expect(rowOf(spec, id).active, isFalse);
      expect(rowOf(spec, id).subtitle, l10n.libraryNothingToPlay);
    }
    expect(spec.tiles, <MenuItemId>[.playNext, .queueAppend, .playlist]);
    expect(hasRow(spec, MenuItemId.playlist), isFalse);
    expect(hasRow(spec, MenuItemId.favorite), isFalse);
    final bar = spec.actionBar!;
    expect(bar.playNextDisabledReason, l10n.libraryNothingToPlay);
    expect(bar.enqueueDisabledReason, l10n.libraryNothingToPlay);
    expect(bar.favoriteDisabledReason, l10n.libraryNothingToPlay);
  });

  test('rows of an album menu and its action bar', () {
    final spec = _menu();
    expect(rowIds(spec.groups), [
      MenuItemId.play,
      MenuItemId.shuffle,
      MenuItemId.goTo,
      MenuItemId.edit,
    ]);
    expect(rowIds(spec.advanced), <MenuItemId>[.copy, .hide]);
    expect(spec.actionBar?.kind, MenuBarKind.collection);
    expect(spec.actionBar?.queueIds, trackIds(3));
    expect(spec.queueIds, trackIds(3));
    expect(spec.header.subtitle, 'Miles • 2000');
    expect(spec.header.note, '3 songs • 10 min');
    expect(hasRow(spec, MenuItemId.delete), isFalse);
    expect(rowOf(spec, MenuItemId.edit).subtitle, '3 songs');
  });

  test('play and shuffle take the album ids with its context', () {
    final spec = _menu();
    final context = PlayContext(
      PlayContextKind.album,
      ref: albumKeyOf('Blue', 'Miles').encode(),
      label: 'Blue',
    );
    expect(
      rowOf(spec, MenuItemId.play).action,
      MenuAction.play(trackIds(3), shuffle: false, context: context),
    );
    expect(
      rowOf(spec, MenuItemId.shuffle).action,
      MenuAction.play(trackIds(3), shuffle: true, context: context),
    );
    expect(spec.actionBar!.favoriteToggle?.call(false), isA<RunAction>());
    expect(spec.actionBar!.favoriteDisabledReason, isNull);
    expect(
      _menu(tracks: 0).actionBar!.favoriteDisabledReason,
      l10n.libraryNothingToPlay,
    );
  });

  test(
    'dimmed set and Advanced rows for local, mixed, and online-only albums',
    () {
      final local = _menu();
      expect(rowOf(local, MenuItemId.edit).active, isTrue);
      expect(hasRow(local, MenuItemId.delete), isFalse);
      expect(rowOf(local, MenuItemId.hide).soon, isFalse);
      expect(rowOf(local, MenuItemId.hide).active, isTrue);
      expect(rowOf(local, MenuItemId.hide).action, isA<RunAction>());

      // Mixed album ("dont smile at me": 1 local + 1 online).
      final mixed = buildAlbumMenu(
        AlbumMenuData(
          album: albumSummary('dont smile at me', 'Billie Eilish', tracks: 2),
          key: albumKeyOf('dont smile at me', 'Billie Eilish'),
          ids: trackIds(2),
          folders: [folderRef('Pop', songs: 1)],
          kinds: (local: 1, remote: 1),
        ),
        const MenuOrigin.list(),
        env(),
      );
      expect(rowIds(mixed.advanced), <MenuItemId>[.copy, .hide]);
      expect(rowOf(mixed, MenuItemId.hide).active, isTrue);
      expect(
        rowOf(mixed, MenuItemId.hide).subtitle,
        '1 local song: keep files · 1 online song: remove',
      );
      expect(hasRow(mixed, MenuItemId.delete), isFalse);
      expect(hasRow(mixed, MenuItemId.edit), isTrue);

      // Online-only album ("After Hours": 0 local + 8 online).
      final onlineOnly = buildAlbumMenu(
        AlbumMenuData(
          album: albumSummary('After Hours', 'The Weeknd', tracks: 8),
          key: albumKeyOf('After Hours', 'The Weeknd'),
          ids: trackIds(8),
          folders: const [],
          kinds: (local: 0, remote: 8),
        ),
        const MenuOrigin.list(),
        env(),
      );
      expect(rowIds(onlineOnly.advanced), <MenuItemId>[.copy, .libraryRemove]);
      final remove = rowOf(onlineOnly, MenuItemId.libraryRemove);
      expect(remove.title, 'Remove from library');
      expect(remove.subtitle, '8 online songs');
      expect(remove.icon, KIcons.removeFromLibrary);
      expect(remove.active, isTrue);
      expect(hasRow(onlineOnly, MenuItemId.delete), isFalse);
      expect(rowOf(onlineOnly, MenuItemId.edit).active, isTrue);
    },
  );

  test('album of WebDAV present songs gets local-only hide row and can be excluded', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      ],
    );
    addTearDown(container.dispose);

    final dav = await addSource(
      db,
      kind: SourceKind.webdav,
      uid: 'dav-1',
      name: 'NAS',
    );
    final id1 = TrackId(
      await addLibraryTrack(
        db,
        source: dav,
        locator: 'Music/1.flac',
        title: 'Ocean Eyes',
        artists: ['Billie Eilish'],
        album: 'dont smile at me',
        albumArtist: 'Billie Eilish',
      ),
    );
    final id2 = TrackId(
      await addLibraryTrack(
        db,
        source: dav,
        locator: 'Music/2.flac',
        title: 'Copycat',
        artists: ['Billie Eilish'],
        album: 'dont smile at me',
        albumArtist: 'Billie Eilish',
      ),
    );
    final spec = await albumMenuSpec(
      container,
      env(),
      albumKeyOf('dont smile at me', 'Billie Eilish'),
      const MenuOrigin.list(),
    );
    expect(rowIds(spec.advanced), <MenuItemId>[.copy, .hide]);
    expect(rowOf(spec, MenuItemId.hide).active, isTrue);
    expect(rowOf(spec, MenuItemId.hide).subtitle, l10n.libraryMenuHideNote);
    expect(hasRow(spec, MenuItemId.delete), isFalse);
    expect(hasRow(spec, MenuItemId.edit), isTrue);

    final exclusion = await MembershipRepository(db).exclude([id1, id2], 5000);
    expect(exclusion.ids, {id1, id2});
  });

  test('own page: Play and Shuffle outside without "Go to album"', () {
    final spec = _menu(
      origin: const MenuOrigin.own(),
      owners: [ArtistRef(ArtistKey('miles'), 'Miles')],
    );
    expect(rowIds(spec.groups), <MenuItemId>[.play, .shuffle, .goTo, .edit]);
    expect(rowIds(spec.advanced), <MenuItemId>[.copy, .hide]);
    expect(
      goLocations(spec),
      isNot(contains(LibraryLocations.album(albumKeyOf('Blue', 'Miles')))),
    );
    expect(
      goLocations(spec),
      contains(LibraryLocations.artist(ArtistKey('miles'))),
    );
  });

  test('folders: none, one with reveal button, several in Go to sub-page', () {
    final noFolders = _menu(folders: []);
    expect(rowOf(noFolders, MenuItemId.goTo).page, isNull);
    expect(
      rowOf(noFolders, MenuItemId.goTo).action,
      MenuAction.go(LibraryLocations.album(albumKeyOf('Blue', 'Miles'))),
    );

    final one = _menu(origin: const MenuOrigin.own(), folders: [3]);
    expect(rowOf(one, MenuItemId.goTo).trailing, isNotNull);

    final many = _menu(origin: const MenuOrigin.own(), folders: [2, 1]);
    expect(rowOf(many, MenuItemId.goTo).page, goToPageKey);
    final goRows = many.pages[goToPageKey]!.groups.expand((g) => g).toList();
    expect(goRows, hasLength(2));
    expect(goRows.every((r) => r.trailing != null), isTrue);
  });

  test('without a file manager the one-folder row has no reveal button', () {
    expect(
      rowOf(
        _menu(origin: const MenuOrigin.own(), canReveal: false),
        MenuItemId.goTo,
      ).trailing,
      isNull,
    );
  });

  test('VA album shows "Various Artists" in header and dimmed Go to when sole target', () {
    final spec = _menu(
      origin: const MenuOrigin.own(),
      folders: const [],
      isVa: true,
    );
    expect(spec.header.subtitle, startsWith('Various Artists • 2000'));
    final row = rowOf(spec, MenuItemId.goTo);
    expect(row.enabled, isFalse);
    expect(row.subtitle, 'Various Artists');
  });

  test(
    'owners: 1 direct link on own page, 2+ in Go to sub-page (no chips)',
    () {
      final one = rowOf(
        _menu(
          origin: const MenuOrigin.own(),
          folders: const [],
          owners: [ArtistRef(ArtistKey('miles'), 'Miles')],
        ),
        MenuItemId.goTo,
      );
      expect(one.subtitle, 'Miles');
      expect(
        (one.action! as GoAction).location,
        LibraryLocations.artist(ArtistKey('miles')),
      );

      final two = _menu(
        origin: const MenuOrigin.own(),
        folders: const [],
        owners: [
          ArtistRef(ArtistKey('a'), 'Alice'),
          ArtistRef(ArtistKey('b'), 'Bob'),
        ],
      );
      expect(rowOf(two, MenuItemId.goTo).page, goToPageKey);
      expect(rowOf(two, MenuItemId.goTo).chips, isEmpty);
      expect(two.pages[goToPageKey]!.groups.single.map((r) => r.title), [
        'Alice',
        'Bob',
      ]);

      final four = _menu(
        origin: const MenuOrigin.own(),
        folders: const [],
        owners: [
          ArtistRef(ArtistKey('a'), 'A'),
          ArtistRef(ArtistKey('b'), 'B'),
          ArtistRef(ArtistKey('c'), 'C'),
          ArtistRef(ArtistKey('d'), 'D'),
        ],
      );
      expect(rowOf(four, MenuItemId.goTo).page, goToPageKey);
      expect(four.pages[goToPageKey]!.groups.single, hasLength(4));
    },
  );

  group('real openAlbumMenu removal flows', () {
    Future<BuildContext> pumpHost(
      WidgetTester tester,
      ProviderContainer container,
    ) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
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
      return ctx;
    }

    testWidgets(
      'tapping Remove from library on an online-only album names the group, removes only its songs, and supports Undo',
      (tester) async {
        final db = openTestDb();
        addTearDown(db.close);
        final remoteSrc = await addSource(
          db,
          kind: SourceKind.plugin,
          name: 'Audius',
          root: 'audius',
        );
        final r1 = TrackId(
          await addLibraryTrack(
            db,
            source: remoteSrc,
            locator: 'r-1',
            title: 'Blinding Lights',
            artists: ['The Weeknd'],
            album: 'After Hours',
            albumArtist: 'The Weeknd',
            status: TrackStatus.remote,
          ),
        );
        final r2 = TrackId(
          await addLibraryTrack(
            db,
            source: remoteSrc,
            locator: 'r-2',
            title: 'Save Your Tears',
            artists: ['The Weeknd'],
            album: 'After Hours',
            albumArtist: 'The Weeknd',
            status: TrackStatus.remote,
          ),
        );
        final other = TrackId(
          await addLibraryTrack(
            db,
            source: remoteSrc,
            locator: 'r-other',
            title: 'Starboy',
            artists: ['The Weeknd'],
            album: 'Starboy',
            albumArtist: 'The Weeknd',
            status: TrackStatus.remote,
          ),
        );
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
          ],
        );
        addTearDown(container.dispose);
        await container.read(libraryMembershipProvider).addRemote([
          r1,
          r2,
          other,
        ], 1500);

        final ctx = await pumpHost(tester, container);
        final menu = openAlbumMenu(
          ctx,
          albumKeyOf('After Hours', 'The Weeknd'),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Advanced'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Remove from library'));
        await tester.pumpAndSettle();

        expect(
          find.text(
            '2 songs from “After Hours” will no longer be in your library.',
          ),
          findsOneWidget,
        );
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
        await expectLibraryMembershipInvariant(db);

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(await visible(), unorderedEquals([r1, r2, other]));
        await expectLibraryMembershipInvariant(db);
      },
    );

    testWidgets(
      'tapping mixed Remove from library on a mixed album hides local, removes remote, and supports Undo',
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
            artists: ['Billie Eilish'],
            album: 'dont smile at me',
            albumArtist: 'Billie Eilish',
          ),
        );
        final r1 = TrackId(
          await addLibraryTrack(
            db,
            source: remoteSrc,
            locator: 'r-1',
            title: 'Bellyache',
            artists: ['Billie Eilish'],
            album: 'dont smile at me',
            albumArtist: 'Billie Eilish',
            status: TrackStatus.remote,
          ),
        );
        final other = TrackId(
          await addLibraryTrack(
            db,
            source: localSrc,
            locator: 'l-2.flac',
            title: 'Other Song',
            artists: ['Other'],
            album: 'Other Album',
            albumArtist: 'Other',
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

        final ctx = await pumpHost(tester, container);
        final menu = openAlbumMenu(
          ctx,
          albumKeyOf('dont smile at me', 'Billie Eilish'),
        );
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
        await expectLibraryMembershipInvariant(db);

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(await visible(), unorderedEquals([local1, r1, other]));
        await expectLibraryMembershipInvariant(db);
      },
    );
  });
}
