import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/browse/song_ids_query.dart';
import 'package:hilody/src/library/data/favorites_repository.dart';
import 'package:hilody/src/library/domain/browse/list_sort.dart';
import 'package:hilody/src/library/domain/browse/menu_targets.dart';
import 'package:hilody/src/library/domain/browse/song_scope.dart';
import 'package:hilody/src/library/domain/browse/sort_order.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/state/membership/membership_providers.dart';
import 'package:hilody/src/library/ui/library_locations.dart';
import 'package:hilody/src/library/ui/menus/menu_layout.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/library/state/menus/online_song_entry.dart';
import 'package:hilody/src/library/ui/menus/online_song_menu_spec.dart';
import 'package:hilody/src/library/ui/menus/open_menu.dart';
import 'package:hilody/src/library/ui/menus/song_menu.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';
import 'package:hilody_ui/hilody_ui.dart'
    show KDestructiveButton, KIcons, SelectionRow, buildHilodyTheme;
import 'package:material_ui/material_ui.dart';

import '../../../database/support/test_db.dart';
import '../../../support/memory_settings_store.dart';
import '../../browse/support/library_fixture.dart';
import '../membership/membership_invariant.dart';
import 'menu_fixtures.dart';

const _artistPlace = OnlinePlace(location: '/online/a/1', name: 'The Weeknd');
const _albumPlace = OnlinePlace(location: '/online/al/9', name: 'After Hours');
const _web = 'https://audius.co/weeknd/blinding-lights';

/// Everything the plugin can open for the song.
const _full = OnlineSongLinks(
  artists: [OnlineTextPiece('The Weeknd', place: _artistPlace)],
  album: OnlineAlbum('After Hours', place: _albumPlace),
  webLink: _web,
);

/// The stored ids are missing (an old row): the texts stay plain.
const _oldRow = OnlineSongLinks(
  artists: [OnlineTextPiece('The Weeknd')],
  album: OnlineAlbum('After Hours'),
  webLink: _web,
);

/// What the port gives for a removed plugin: the texts plain, the link kept.
const _plainLink = OnlineSongLinks(
  artists: [OnlineTextPiece('The Weeknd')],
  album: OnlineAlbum('After Hours'),
  webLink: _web,
);

const _noLink = OnlineSongLinks(
  artists: [OnlineTextPiece('The Weeknd', place: _artistPlace)],
  album: OnlineAlbum('After Hours', place: _albumPlace),
);

final _opened = <String>[];

OnlineMenuFacts _facts(
  TrackSourceState state,
  OnlineSongLinks? links, {
  String name = 'Audius',
}) => OnlineMenuFacts(
  state: state,
  sourceName: name,
  links: links,
  openLink: (BuildContext _, String url) async => _opened.add(url),
);

MenuSpec _menu(
  OnlineMenuFacts? facts, {
  MenuOrigin origin = const MenuOrigin.list(),
  bool favorite = false,
  bool inLibrary = false,
  bool isCloud = false,
  String? webUrl,
  String? album = 'After Hours',
  List<String> linkArtists = const ['The Weeknd'],
}) => buildSongMenu(
  SongMenuData(
    info: TrackInfo(
      id: TrackId(1),
      title: 'Blinding Lights',
      status: TrackAvailability.remote,
      relPath: 'x',
      artist: 'The Weeknd',
      album: album,
      durationMs: 200000,
      remote: isCloud
          ? null
          : RemoteTrackInfo(
              sourceId: 2,
              installId: 'audius',
              locator: 'x',
              webUrl: webUrl,
            ),
      cloudSourceUid: isCloud ? 'u1' : null,
      cloudSourceKind: isCloud ? SourceKind.subsonic : null,
    ),
    links: trackLinks(
      artists: linkArtists,
      album: album,
      folder: '',
      sourceName: isCloud ? 'Navidrome' : 'Audius',
    ),
    favorite: favorite,
    selected: false,
    inLibrary: inLibrary,
    online: facts,
    openLyrics: (_) async => false,
  ),
  origin,
  env(),
);

List<List<MenuItemId>> _ids(MenuSpec s) => [
  for (final g in s.groups) [for (final i in g) i.id],
];

void main() {
  test('five rows without a plugin web link need no submenu or edit', () {
    final spec = _menu(_facts(TrackSourceState.available, _noLink));
    expect(rowIds(spec.groups), [
      MenuItemId.library,
      MenuItemId.lyrics,
      MenuItemId.select,
      MenuItemId.goTo,
      MenuItemId.copy,
    ]);
    expect(spec.advanced, isEmpty);
    expect(hasRow(spec, MenuItemId.edit), isFalse);
    expect(spec.favoriteClosesWhenOff, isTrue);
    final inside = _menu(
      _facts(TrackSourceState.available, _noLink),
      inLibrary: true,
    );
    expect(rowOf(inside, MenuItemId.edit).active, isTrue);
    expect(inside.favoriteClosesWhenOff, isFalse);
  });

  setUp(() {
    _opened.clear();
  });

  test(
    'a playable song not in library uses canonical group order with action bar',
    () {
      final spec = _menu(_facts(TrackSourceState.available, _full));
      expect(_ids(spec), [
        [MenuItemId.library, MenuItemId.lyrics, MenuItemId.select],
        [MenuItemId.goTo],
      ]);
      expect(rowIds(spec.advanced), [MenuItemId.copy, MenuItemId.openOnSource]);
      expect(spec.actionBar?.kind, MenuBarKind.song);
      expect(spec.actionBar!.queueIds, [TrackId(1)]);
      expect(spec.header.note, '3:20 · Audius');
      final lib = rowOf(spec, MenuItemId.library);
      expect(lib.title, 'Add to library');
      expect(lib.icon, KIcons.addToLibrary);
      expect(lib.active, isTrue);
    },
  );

  test(
    'plugin song in library uses Library destinations and Remove in Advanced',
    () {
      final spec = _menu(
        _facts(TrackSourceState.available, _full),
        inLibrary: true,
      );
      expect(_ids(spec), [
        [MenuItemId.lyrics, MenuItemId.select],
        [MenuItemId.goTo, MenuItemId.edit],
      ]);
      expect(rowIds(spec.advanced), [
        MenuItemId.copy,
        MenuItemId.openOnSource,
        MenuItemId.libraryRemove,
      ]);
      expect(
        goLocations(spec),
        containsAll([
          LibraryLocations.album(albumKeyOf('After Hours', 'Miles')),
          LibraryLocations.artist(ArtistKey(groupKey('The Weeknd'))),
        ]),
      );
      final lib = rowOf(spec, MenuItemId.libraryRemove);
      expect(lib.title, 'Remove from library');
      expect(lib.icon, KIcons.removeFromLibrary);
      expect(lib.active, isTrue);
    },
  );

  test('in-library online song omits album from Go to when missing or on its own album page', () {
    final noAlbum = _menu(
      _facts(TrackSourceState.available, _full),
      inLibrary: true,
      album: null,
    );
    expect(rowOf(noAlbum, MenuItemId.goTo).page, isNull);
    expect(
      rowOf(noAlbum, MenuItemId.goTo).action,
      MenuAction.go(LibraryLocations.artist(ArtistKey(groupKey('The Weeknd')))),
    );

    final ownAlbum = _menu(
      _facts(TrackSourceState.available, _full),
      inLibrary: true,
      origin: MenuOrigin.album(albumKeyOf('After Hours', 'Miles')),
    );
    expect(rowOf(ownAlbum, MenuItemId.goTo).page, isNull);
    expect(
      rowOf(ownAlbum, MenuItemId.goTo).action,
      MenuAction.go(LibraryLocations.artist(ArtistKey(groupKey('The Weeknd')))),
    );
  });

  test('in-library online song with albumKey and empty title keeps Album destination with untitled fallback', () {
    final key = albumKeyOf('After Hours', 'The Weeknd');
    final info = TrackInfo(
      id: TrackId(1),
      title: 'Blinding Lights',
      status: TrackAvailability.remote,
      relPath: 'x',
      artist: 'The Weeknd',
      album: '',
      durationMs: 200000,
      remote: const RemoteTrackInfo(
        sourceId: 2,
        installId: 'audius',
        locator: 'x',
      ),
    );
    final withArtist = buildSongMenu(
      SongMenuData(
        info: info,
        links: TrackLinks(
          albumKey: key,
          albumTitle: '',
          artists: [ArtistRef(ArtistKey(groupKey('The Weeknd')), 'The Weeknd')],
          albumArtists: const [],
          folder: null,
          sourceName: 'Audius',
        ),
        favorite: false,
        selected: false,
        inLibrary: true,
        online: _facts(TrackSourceState.available, _full),
      ),
      const MenuOrigin.list(),
      env(),
    );
    final goRows = withArtist.pages[goToPageKey]!.groups.single;
    expect(goRows.first.title, l10n.libraryMenuUntitledAlbum);
    expect(goRows.first.action, MenuAction.go(LibraryLocations.album(key)));

    // Sole destination when artist is also missing -> direct Go to album row.
    final soleAlbum = buildSongMenu(
      SongMenuData(
        info: info,
        links: TrackLinks(
          albumKey: key,
          albumTitle: '',
          artists: const [],
          albumArtists: const [],
          folder: null,
          sourceName: 'Audius',
        ),
        favorite: false,
        selected: false,
        inLibrary: true,
        online: _facts(TrackSourceState.available, _full),
      ),
      const MenuOrigin.list(),
      env(),
    );
    final goRow = rowOf(soleAlbum, MenuItemId.goTo);
    expect(goRow.page, isNull);
    expect(goRow.title, l10n.libraryMenuGoAlbum);
    expect(goRow.subtitle, l10n.libraryMenuUntitledAlbum);
    expect(goRow.action, MenuAction.go(LibraryLocations.album(key)));
  });

  test('not-in-library Go to sub-page opens the plugin pages with the name as extra', () {
    final spec = _menu(_facts(TrackSourceState.available, _full));
    final rows = spec.pages[goToPageKey]!.groups.single;
    expect(rows.map((r) => r.title), ['After Hours', 'The Weeknd']);
    expect(
      rows[0].action,
      const MenuAction.go('/online/al/9', extra: 'After Hours'),
    );
    expect(
      rows[1].action,
      const MenuAction.go('/online/a/1', extra: 'The Weeknd'),
    );
  });

  test('several artists with pages are rows in Go to sub-page; one with none is left out', () {
    const links = OnlineSongLinks(
      artists: [
        OnlineTextPiece(
          'A',
          place: OnlinePlace(location: '/a', name: 'A'),
        ),
        OnlineTextPiece(' & B', place: null),
        OnlineTextPiece(
          'C',
          place: OnlinePlace(location: '/c', name: 'C'),
        ),
      ],
    );
    final spec = _menu(_facts(TrackSourceState.available, links));
    final rows = spec.pages[goToPageKey]!.groups.single;
    expect(rows.map((r) => r.title), ['A', 'C']);
    expect(rows.first.action, const MenuAction.go('/a', extra: 'A'));
  });

  testWidgets(
    'copy sub-page has the link and open hands the link to the app with source name',
    (tester) async {
      final spec = _menu(
        _facts(TrackSourceState.available, _full, name: 'Audius'),
      );
      final copyRows = spec.pages[copyPageKey]!.groups.single;
      expect(
        copyRows.map((r) => r.action),
        contains(const MenuAction.copy(_web)),
      );
      final open = rowOf(spec, MenuItemId.openOnSource);
      expect(open.title, 'Open on Audius');
      late BuildContext context;
      await tester.pumpWidget(
        Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      );
      await (open.action! as RunAction).run(context);
      expect(_opened, [_web]);
    },
  );

  test('a removed plugin keeps stored link in Copy, dims Open on source, and keeps Remove in Advanced', () {
    final spec = _menu(
      _facts(TrackSourceState.removed, _plainLink),
      inLibrary: true,
    );
    expect(_ids(spec), [
      [MenuItemId.lyrics, MenuItemId.select],
      [MenuItemId.goTo, MenuItemId.edit],
    ]);
    expect(spec.actionBar, isNotNull);
    expect(spec.actionBar!.playNextDisabledReason, isNotNull);
    expect(spec.actionBar!.enqueueDisabledReason, isNotNull);
    expect(
      spec.pages[copyPageKey]!.groups.single.map((r) => r.action),
      contains(const MenuAction.copy(_web)),
    );
    expect(rowOf(spec, MenuItemId.openOnSource).enabled, isFalse);
    expect(rowOf(spec, MenuItemId.openOnSource).action, isNull);
    expect(rowOf(spec, MenuItemId.libraryRemove).enabled, isTrue);
    expect(rowOf(spec, MenuItemId.libraryRemove).title, 'Remove from library');
    expect(spec.actionBar!.playNextDisabledReason, isNotNull);
    expect(spec.actionBar!.enqueueDisabledReason, isNotNull);
    expect(spec.header.note, '3:20 · Plugin removed · Audius');
    expect(spec.header.noteDanger, isTrue);

    // Fallback to remote.webUrl when port links are null (removed or not yet loaded).
    final fallback = _menu(
      _facts(TrackSourceState.removed, null),
      webUrl: _web,
    );
    expect(rowOf(fallback, MenuItemId.openOnSource).enabled, isFalse);
    expect(
      fallback.pages[copyPageKey]!.groups.single.map((r) => r.action),
      contains(const MenuAction.copy(_web)),
    );

    final pendingWithStored = _menu(null, webUrl: _web);
    expect(
      pendingWithStored.pages[copyPageKey]!.groups.single.map((r) => r.action),
      contains(const MenuAction.copy(_web)),
    );

    // No link known at all -> openOnSource and Copy link stay out.
    final none = _menu(_facts(TrackSourceState.removed, _noLink));
    expect(hasRow(none, MenuItemId.openOnSource), isFalse);
    expect(
      none.pages[copyPageKey]!.groups.single.map((r) => r.title),
      isNot(contains(_web)),
    );
  });

  test('cloud row in library gets Library go-to and Remove in Advanced, never web links', () {
    final spec = _menu(null, isCloud: true, inLibrary: true);
    expect(_ids(spec), [
      [MenuItemId.lyrics, MenuItemId.select],
      [MenuItemId.goTo, MenuItemId.edit],
    ]);
    expect(rowIds(spec.advanced), [MenuItemId.copy, MenuItemId.libraryRemove]);
    expect(hasRow(spec, MenuItemId.openOnSource), isFalse);
    expect(hasRow(spec, MenuItemId.radio), isFalse);
    expect(rowOf(spec, MenuItemId.libraryRemove).title, 'Remove from library');
  });

  test('cloud row not in library gets no go-to, no web links, and Add row', () {
    final spec = _menu(null, isCloud: true, inLibrary: false);
    expect(_ids(spec), [
      [MenuItemId.library, MenuItemId.lyrics, MenuItemId.select],
      [MenuItemId.copy],
    ]);
    expect(hasRow(spec, MenuItemId.goTo), isFalse);
    expect(hasRow(spec, MenuItemId.openOnSource), isFalse);
    expect(hasRow(spec, MenuItemId.radio), isFalse);
    expect(rowOf(spec, MenuItemId.library).title, 'Add to library');
  });

  test('cloud row ignores plugin facts even when caller passes non-null OnlineMenuFacts', () {
    final outSpec = _menu(
      _facts(TrackSourceState.available, _full, name: 'Audius'),
      isCloud: true,
      inLibrary: false,
    );
    expect(hasRow(outSpec, MenuItemId.goTo), isFalse);
    expect(hasRow(outSpec, MenuItemId.openOnSource), isFalse);
    expect(outSpec.header.note, '3:20 · Navidrome');

    final inSpec = _menu(
      _facts(TrackSourceState.removed, _plainLink, name: 'Audius'),
      isCloud: true,
      inLibrary: true,
    );
    expect(hasRow(inSpec, MenuItemId.openOnSource), isFalse);
    expect(inSpec.actionBar!.queueIds, [TrackId(1)]);
    expect(inSpec.header.note, '3:20 · Navidrome');
  });

  test('a locked source disables the queue tiles, shows Select in body and source name', () {
    final spec = _menu(_facts(TrackSourceState.locked, _full));
    expect(spec.actionBar, isNotNull);
    expect(spec.actionBar!.queueIds, [TrackId(1)]);
    expect(spec.actionBar!.playNextDisabledReason, isNotNull);
    expect(spec.actionBar!.enqueueDisabledReason, isNotNull);
    expect(spec.header.note, '3:20 · Audius');
    expect(rowOf(spec, MenuItemId.select).active, isTrue);
  });

  test(
    'an old row without ids has no Go to when not in library, keeps Copy link',
    () {
      final spec = _menu(_facts(TrackSourceState.available, _oldRow));
      expect(hasRow(spec, MenuItemId.goTo), isFalse);
      expect(
        spec.pages[copyPageKey]!.groups.single.map((r) => r.action),
        contains(const MenuAction.copy(_web)),
      );
    },
  );

  test(
    'a song without a usable link has no Open on source and no link in Copy',
    () {
      final spec = _menu(_facts(TrackSourceState.available, _noLink));
      expect(hasRow(spec, MenuItemId.openOnSource), isFalse);
      expect(
        spec.pages[copyPageKey]!.groups.single.map((r) => r.title),
        isNot(contains(_web)),
      );
      expect(hasRow(spec, MenuItemId.goTo), isTrue);
    },
  );

  test('a port that failed drops Go to and Open on source and still opens', () {
    final spec = _menu(_facts(TrackSourceState.available, null));
    expect(_ids(spec), [
      [MenuItemId.library, MenuItemId.lyrics, MenuItemId.select],
      [MenuItemId.copy],
    ]);
    expect(spec.actionBar!.queueIds, [TrackId(1)]);
  });

  test('the favourite bar slot follows the state', () {
    final spec = _menu(
      _facts(TrackSourceState.available, _full),
      favorite: true,
    );
    expect(spec.actionBar!.favoriteOn, isTrue);
  });

  testWidgets('tapping Add to library sets in_library = 1 and shows toast', (
    tester,
  ) async {
    final db = openTestDb();
    addTearDown(db.close);
    final src = await addSource(
      db,
      kind: SourceKind.plugin,
      name: 'Audius',
      root: 'audius',
    );
    final id = TrackId(
      await addLibraryTrack(
        db,
        source: src,
        locator: 'r-add',
        title: 'Blinding Lights',
        artists: ['The Weeknd'],
        status: TrackStatus.remote,
      ),
    );
    final container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    late BuildContext ctx;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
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

    final spec = buildSongMenu(
      SongMenuData(
        info: TrackInfo(
          id: id,
          title: 'Blinding Lights',
          status: TrackAvailability.remote,
          relPath: 'r-add',
          artist: 'The Weeknd',
          remote: RemoteTrackInfo(
            sourceId: src,
            installId: 'audius',
            locator: 'r-add',
          ),
        ),
        links: trackLinks(
          artists: const ['The Weeknd'],
          album: null,
          folder: '',
        ),
        favorite: false,
        selected: false,
        inLibrary: false,
      ),
      const MenuOrigin.list(),
      env(),
    );

    await (rowOf(spec, MenuItemId.library).action! as RunAction).run(ctx);
    await tester.pumpAndSettle();

    expect(await container.read(libraryMembershipProvider).inLibraryOf([id]), {
      id,
    });
    expect(find.text('Added to library'), findsOneWidget);
  });

  group('real openSongMenu interactions', () {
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
      'tapping favorite on an online song outside the library closes the menu instead of showing stale Add to library; reopening shows Remove from library and un-favoriting closes menu to ask',
      (tester) async {
        final db = openTestDb();
        addTearDown(db.close);
        final cloudSrc = await addSource(
          db,
          kind: SourceKind.subsonic,
          uid: 'u1',
          name: 'Navidrome',
        );
        final id = TrackId(
          await addLibraryTrack(
            db,
            source: cloudSrc,
            locator: 'sub-1',
            title: 'Bellyache',
            artists: ['Billie Eilish'],
            album: 'dont smile at me',
            albumArtist: 'Billie Eilish',
            status: TrackStatus.remote,
          ),
        );
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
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
        addTearDown(container.dispose);
        // Nothing on the bare host watches favorites: keep the stream live.
        final favSub = container.listen(favoriteTrackIdsProvider, (_, _) {});
        addTearDown(favSub.close);

        final info = TrackInfo(
          id: id,
          title: 'Bellyache',
          status: TrackAvailability.remote,
          relPath: 'sub-1',
          artist: 'Billie Eilish',
          album: 'dont smile at me',
          cloudSourceUid: 'u1',
          cloudSourceKind: SourceKind.subsonic,
        );
        final ctx = await pumpHost(tester, container);

        // Open menu while outside library: shows the header heart + Add to library.
        final firstMenu = openSongMenu(ctx, info);
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel('Add to favorites'), findsOneWidget);
        expect(find.text('Add to library'), findsOneWidget);
        expect(find.text('Remove from library'), findsNothing);

        // Tap heart: closes menu (no stale Add to library alongside Liked),
        // and DB trigger adds the song to the Library.
        await tester.tap(find.bySemanticsLabel('Add to favorites'));
        await tester.pumpAndSettle();

        expect(find.text('Add to library'), findsNothing);
        expect(find.bySemanticsLabel('Remove from favorites'), findsNothing);
        await firstMenu;
        expect(
          await container.read(libraryMembershipProvider).inLibraryOf([id]),
          {id},
        );
        expect(await FavoritesRepository(db).watchIds().first, contains(id));

        // Re-opening reflects Library membership; tapping Liked
        // closes the menu and opens the un-heart confirmation dialog.
        final secondMenu = openSongMenu(ctx, info);
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel('Remove from favorites'), findsOneWidget);
        expect(find.text('Add to library'), findsNothing);
        expect(find.text('Go to'), findsOneWidget);

        await tester.tap(find.bySemanticsLabel('Remove from favorites'));
        await tester.pumpAndSettle();
        expect(find.text('Remove from Favorites?'), findsOneWidget);
        expect(find.text('Go to'), findsNothing);

        // Cancel writes nothing.
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await secondMenu;
        expect(
          await container.read(libraryMembershipProvider).inLibraryOf([id]),
          {id},
        );
        expect(await FavoritesRepository(db).watchIds().first, contains(id));
      },
    );

    testWidgets(
      'un-favoriting an online song from the real song menu with box on leaves Undo hit-testable without closing the menu by hand',
      (tester) async {
        final db = openTestDb();
        addTearDown(db.close);
        final pluginSrc = await addSource(
          db,
          kind: SourceKind.plugin,
          name: 'Audius',
          root: 'audius',
        );
        final localSrc = await addSource(db);
        final local1 = TrackId(
          await addLibraryTrack(
            db,
            source: localSrc,
            locator: 'loc-1.flac',
            title: 'Local',
            artists: ['Artist'],
          ),
        );
        final r1 = TrackId(
          await addLibraryTrack(
            db,
            source: pluginSrc,
            locator: 'r-menu-1',
            title: 'Blinding Lights',
            artists: ['The Weeknd'],
            album: 'After Hours',
            status: TrackStatus.remote,
          ),
        );
        final r2 = TrackId(
          await addLibraryTrack(
            db,
            source: pluginSrc,
            locator: 'r-menu-2',
            title: 'Save Your Tears',
            artists: ['The Weeknd'],
            status: TrackStatus.remote,
          ),
        );
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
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
        addTearDown(container.dispose);
        // Nothing on the bare host watches favorites: keep the stream live.
        final favSub = container.listen(favoriteTrackIdsProvider, (_, _) {});
        addTearDown(favSub.close);
        await container.read(libraryMembershipProvider).addRemote([
          r1,
          r2,
        ], 1000);
        await FavoritesRepository(db).setFavorite([r1], true);
        final pl = await addPlaylist(db, uid: 'pl-chill', name: 'Chill');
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

        final ctx = await pumpHost(tester, container);
        final r1Info = TrackInfo(
          id: r1,
          title: 'Blinding Lights',
          status: TrackAvailability.remote,
          relPath: 'r-menu-1',
          artist: 'The Weeknd',
          album: 'After Hours',
          remote: RemoteTrackInfo(
            sourceId: pluginSrc,
            installId: 'audius',
            locator: 'r-menu-1',
          ),
        );

        // Confirm with box ON: Undo SnackBar is immediately hit-testable with no manual dismiss.
        final menu = openSongMenu(ctx, r1Info);
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Remove from favorites'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(SelectionRow));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(KDestructiveButton));
        await tester.pumpAndSettle();

        expect(await FavoritesRepository(db).watchIds().first, isEmpty);
        expect(
          await container.read(libraryMembershipProvider).inLibraryOf([r1]),
          isEmpty,
        );
        expect(find.text('Undo').hitTestable(), findsOneWidget);
        await menu;

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();

        expect(await FavoritesRepository(db).watchIds().first, contains(r1));
        expect(
          await container.read(libraryMembershipProvider).inLibraryOf([r1]),
          {r1},
        );
        final row = await (db.select(
          db.tracks,
        )..where((t) => t.id.equals(r1.value))).getSingle();
        expect(row.addedAt, 1000);
        final entries = await db
            .customSelect(
              'SELECT uid, sort_key, added_at FROM playlist_entries '
              'WHERE playlist_id = ? AND deleted_at IS NULL ORDER BY sort_key, uid',
              variables: [Variable.withInt(pl)],
            )
            .get();
        expect(
          entries
              .map(
                (r) => (
                  r.read<String>('uid'),
                  r.read<String>('sort_key'),
                  r.read<int>('added_at'),
                ),
              )
              .toList(),
          [('e-loc', 'a0', 1100), ('e-r1', 'a1', 1200), ('e-r2', 'a2', 1300)],
        );
        await expectLibraryMembershipInvariant(db);

        // Cancel writes nothing.
        final cancelMenu = openSongMenu(ctx, r1Info);
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Remove from favorites'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await cancelMenu;
        expect(await FavoritesRepository(db).watchIds().first, contains(r1));
        expect(
          await container.read(libraryMembershipProvider).inLibraryOf([r1]),
          {r1},
        );
      },
    );

    testWidgets(
      'adding favorite to an online song already in the library keeps the menu open, and un-favoriting with box on closes it and leaves Undo hit-testable',
      (tester) async {
        final db = openTestDb();
        addTearDown(db.close);
        final pluginSrc = await addSource(
          db,
          kind: SourceKind.plugin,
          name: 'Audius',
          root: 'audius',
        );
        final localSrc = await addSource(db);
        final local1 = TrackId(
          await addLibraryTrack(
            db,
            source: localSrc,
            locator: 'loc-live-1.flac',
            title: 'Local',
            artists: ['Artist'],
          ),
        );
        final r1 = TrackId(
          await addLibraryTrack(
            db,
            source: pluginSrc,
            locator: 'r-live-1',
            title: 'Blinding Lights',
            artists: ['The Weeknd'],
            album: 'After Hours',
            status: TrackStatus.remote,
          ),
        );
        final r2 = TrackId(
          await addLibraryTrack(
            db,
            source: pluginSrc,
            locator: 'r-live-2',
            title: 'Save Your Tears',
            artists: ['The Weeknd'],
            status: TrackStatus.remote,
          ),
        );
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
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
        addTearDown(container.dispose);
        final favSub = container.listen(favoriteTrackIdsProvider, (_, _) {});
        addTearDown(favSub.close);
        await container.read(libraryMembershipProvider).addRemote([
          r1,
          r2,
        ], 1000);
        final pl = await addPlaylist(db, uid: 'pl-live', name: 'Chill');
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

        final ctx = await pumpHost(tester, container);
        final r1Info = TrackInfo(
          id: r1,
          title: 'Blinding Lights',
          status: TrackAvailability.remote,
          relPath: 'r-live-1',
          artist: 'The Weeknd',
          album: 'After Hours',
          remote: RemoteTrackInfo(
            sourceId: pluginSrc,
            installId: 'audius',
            locator: 'r-live-1',
          ),
        );

        // Song is already in Library and not yet favorited: tapping Favorite
        // keeps the menu open with its live heart action tile.
        final menu = openSongMenu(ctx, r1Info);
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Add to favorites'));
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel('Remove from favorites'), findsOneWidget);
        expect(find.text('Edit song info'), findsOneWidget);

        // Un-favoriting with box ON from that still-open menu pops the menu and
        // leaves Undo hit-testable with nothing closed by hand.
        await tester.tap(find.bySemanticsLabel('Remove from favorites'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(SelectionRow));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(KDestructiveButton));
        await tester.pumpAndSettle();

        expect(find.text('Edit song info'), findsNothing);
        await menu;
        expect(await FavoritesRepository(db).watchIds().first, isEmpty);
        expect(
          await container.read(libraryMembershipProvider).inLibraryOf([r1]),
          isEmpty,
        );
        expect(find.text('Undo').hitTestable(), findsOneWidget);

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();

        expect(await FavoritesRepository(db).watchIds().first, contains(r1));
        expect(
          await container.read(libraryMembershipProvider).inLibraryOf([r1]),
          {r1},
        );
        final row = await (db.select(
          db.tracks,
        )..where((t) => t.id.equals(r1.value))).getSingle();
        expect(row.addedAt, 1000);
        final entries = await db
            .customSelect(
              'SELECT uid, sort_key, added_at FROM playlist_entries '
              'WHERE playlist_id = ? AND deleted_at IS NULL ORDER BY sort_key, uid',
              variables: [Variable.withInt(pl)],
            )
            .get();
        expect(
          entries
              .map(
                (r) => (
                  r.read<String>('uid'),
                  r.read<String>('sort_key'),
                  r.read<int>('added_at'),
                ),
              )
              .toList(),
          [('e-loc', 'a0', 1100), ('e-r1', 'a1', 1200), ('e-r2', 'a2', 1300)],
        );
        await expectLibraryMembershipInvariant(db);
      },
    );

    testWidgets(
      'tapping Remove from library and Add to library through the real menu acts on the right song and supports Undo',
      (tester) async {
        final db = openTestDb();
        addTearDown(db.close);
        final pluginSrc = await addSource(
          db,
          kind: SourceKind.plugin,
          name: 'Audius',
          root: 'audius',
        );
        final r1 = TrackId(
          await addLibraryTrack(
            db,
            source: pluginSrc,
            locator: 'r-1',
            title: 'Blinding Lights',
            artists: ['The Weeknd'],
            album: 'After Hours',
            status: TrackStatus.remote,
          ),
        );
        final r2 = TrackId(
          await addLibraryTrack(
            db,
            source: pluginSrc,
            locator: 'r-2',
            title: 'Save Your Tears',
            artists: ['The Weeknd'],
            album: 'After Hours',
            status: TrackStatus.remote,
          ),
        );
        final r3 = TrackId(
          await addLibraryTrack(
            db,
            source: pluginSrc,
            locator: 'r-3',
            title: 'Starboy',
            artists: ['The Weeknd'],
            status: TrackStatus.remote,
          ),
        );
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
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
        addTearDown(container.dispose);
        // Nothing on the bare host watches favorites: keep the stream live.
        final favSub = container.listen(favoriteTrackIdsProvider, (_, _) {});
        addTearDown(favSub.close);
        await container.read(libraryMembershipProvider).addRemote([
          r1,
          r2,
        ], 1500);
        final pl = await addPlaylist(db, uid: 'pl-menu', name: 'Menu List');
        await addEntry(db, pl, r1.value, sortKey: 'a0', uid: 'e-menu');

        final ctx = await pumpHost(tester, container);
        final r1Info = TrackInfo(
          id: r1,
          title: 'Blinding Lights',
          status: TrackAvailability.remote,
          relPath: 'r-1',
          artist: 'The Weeknd',
          album: 'After Hours',
          remote: RemoteTrackInfo(
            sourceId: pluginSrc,
            installId: 'audius',
            locator: 'r-1',
          ),
        );

        // Tap Remove from library directly in the real menu.
        final removeMenu = openSongMenu(ctx, r1Info);
        await tester.pumpAndSettle();
        expect(find.text('Advanced'), findsNothing);
        await tester.tap(find.text('Remove from library'));
        await tester.pumpAndSettle();

        expect(
          find.text('“Blinding Lights” will no longer be in your library.'),
          findsOneWidget,
        );
        await tester.tap(find.text('Remove from library'));
        await tester.pumpAndSettle();
        await removeMenu;

        Future<List<TrackId>> visible() => songIds(
          db,
          const SongScope.all(),
          SortOrder.by(SortCriterion.title),
          '',
        );
        expect(await visible(), [r2]);
        await expectLibraryMembershipInvariant(db);

        // Tap Undo and confirm r1 and its playlist entry return.
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(await visible(), unorderedEquals([r1, r2]));
        await expectLibraryMembershipInvariant(db);

        // Tap Add to library for r3 through the real menu.
        final r3Info = TrackInfo(
          id: r3,
          title: 'Starboy',
          status: TrackAvailability.remote,
          relPath: 'r-3',
          artist: 'The Weeknd',
          remote: RemoteTrackInfo(
            sourceId: pluginSrc,
            installId: 'audius',
            locator: 'r-3',
          ),
        );
        final addMenu = openSongMenu(ctx, r3Info);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add to library'));
        await tester.pumpAndSettle();
        await addMenu;

        expect(await visible(), unorderedEquals([r1, r2, r3]));
        expect(find.text('Added to library'), findsOneWidget);
        await expectLibraryMembershipInvariant(db);
      },
    );
  });

  group('rows a page adds', () {
    const remove = MenuItemSpec(
      MenuItemId.playlistRemove,
      icon: KIcons.delete,
      title: 'Remove',
    );

    test('playlist removal leads even when provided at the tail', () {
      for (final facts in [
        _facts(TrackSourceState.available, _full),
        _facts(TrackSourceState.removed, _plainLink),
        _facts(TrackSourceState.locked, _full),
        _facts(TrackSourceState.available, _oldRow),
        _facts(TrackSourceState.available, null),
      ]) {
        final spec = withSongPageRows(
          _menu(facts, inLibrary: true),
          l10n: l10n,
          tailGroup: [remove],
        );
        expect(_ids(spec).first, [MenuItemId.playlistRemove]);
      }
    });

    test('the reasons of the play slots survive every page choice', () {
      for (final (favorite, select) in [(false, true), (true, false)]) {
        final bar = withSongPageRows(
          _menu(_facts(TrackSourceState.removed, _full)),
          l10n: l10n,
          favoriteRow: favorite,
          selectRow: select,
        ).actionBar!;
        expect(bar.playNextDisabledReason, isNotNull);
        expect(bar.enqueueDisabledReason, isNotNull);
      }
    });

    test(
      'the Now Playing choices replace the standard tiles and omit Select',
      () {
        for (final state in TrackSourceState.values) {
          final spec = withSongPageRows(
            _menu(_facts(state, _full)),
            l10n: l10n,
            selectRow: false,
            kind: MenuKind.nowPlaying,
          );
          expect(hasRow(spec, MenuItemId.select), isFalse);
          expect(spec.actionBar!.favoriteIds, [TrackId(1)], reason: '$state');
          expect(spec.tiles, [
            MenuItemId.playlist,
            MenuItemId.sleepTimer,
            MenuItemId.lyrics,
          ]);
        }
      },
    );
  });
}
