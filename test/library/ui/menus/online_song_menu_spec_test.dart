import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/browse/song_ids_query.dart';
import 'package:hilody/src/library/data/favorites_repository.dart';
import 'package:hilody/src/library/domain/browse/list_sort.dart';
import 'package:hilody/src/library/domain/browse/song_scope.dart';
import 'package:hilody/src/library/domain/browse/sort_order.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/state/membership/membership_providers.dart';
import 'package:hilody/src/library/ui/library_locations.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/library/ui/menus/online_song_entry.dart';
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

final _copied = <String>[];
final _opened = <String>[];

OnlineMenuFacts _facts(
  TrackSourceState state,
  OnlineSongLinks? links, {
  String name = 'Audius',
}) => OnlineMenuFacts(
  state: state,
  sourceName: name,
  links: links,
  copyLink: (BuildContext _, String url) async => _copied.add(url),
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
  ),
  origin,
  env(),
);

List<List<MenuItemId>> _ids(MenuSpec s) => [
  for (final g in s.groups) [for (final i in g) i.id],
];

const _actions = [
  MenuItemId.playlist,
  MenuItemId.favorite,
  MenuItemId.library,
  MenuItemId.select,
];

void main() {
  setUp(() {
    _copied.clear();
    _opened.clear();
  });

  test('a playable song not in library has the four groups in spec order', () {
    final spec = _menu(_facts(TrackSourceState.available, _full));
    expect(_ids(spec), [
      [MenuItemId.goAlbum, MenuItemId.goArtist],
      [MenuItemId.lyrics],
      _actions,
      [MenuItemId.copyLink, MenuItemId.openOnSource],
    ]);
    expect(spec.queueIds, [TrackId(1)]);
    expect(spec.advanced, isEmpty);
    expect(spec.header.note, 'Audius · 3:20');
    final lib = rowOf(spec, MenuItemId.library);
    expect(lib.title, 'Add to library');
    expect(lib.icon, KIcons.addToLibrary);
    expect(lib.active, isTrue);
  });

  test('plugin song in library uses Library go-to links and Remove row', () {
    final spec = _menu(
      _facts(TrackSourceState.available, _full),
      inLibrary: true,
    );
    expect(_ids(spec), [
      [MenuItemId.goAlbum, MenuItemId.goArtist],
      [MenuItemId.lyrics],
      _actions,
      [MenuItemId.copyLink, MenuItemId.openOnSource],
    ]);
    expect(
      rowOf(spec, MenuItemId.goAlbum).action,
      MenuAction.go(LibraryLocations.album(albumKeyOf('After Hours', 'Miles'))),
    );
    expect(
      rowOf(spec, MenuItemId.goArtist).action,
      MenuAction.go(LibraryLocations.artist(ArtistKey(groupKey('The Weeknd')))),
    );
    final lib = rowOf(spec, MenuItemId.library);
    expect(lib.title, 'Remove from library');
    expect(lib.icon, KIcons.removeFromLibrary);
    expect(lib.active, isTrue);
  });

  test('in-library online song omits album row when missing or on its own album page', () {
    final noAlbum = _menu(
      _facts(TrackSourceState.available, _full),
      inLibrary: true,
      album: null,
    );
    expect(hasRow(noAlbum, MenuItemId.goAlbum), isFalse);
    expect(hasRow(noAlbum, MenuItemId.goArtist), isTrue);

    final ownAlbum = _menu(
      _facts(TrackSourceState.available, _full),
      inLibrary: true,
      origin: MenuOrigin.album(albumKeyOf('After Hours', 'Miles')),
    );
    expect(hasRow(ownAlbum, MenuItemId.goAlbum), isFalse);
    expect(hasRow(ownAlbum, MenuItemId.goArtist), isTrue);
  });

  test(
    'not-in-library go-to rows open the plugin pages with the name as extra',
    () {
      final spec = _menu(_facts(TrackSourceState.available, _full));
      final artist = rowOf(spec, MenuItemId.goArtist);
      expect(artist.title, 'Go to artist: The Weeknd');
      expect(
        artist.action,
        const MenuAction.go('/online/a/1', extra: 'The Weeknd'),
      );
      final album = rowOf(spec, MenuItemId.goAlbum);
      expect(album.title, 'Go to album: After Hours');
      expect(
        album.action,
        const MenuAction.go('/online/al/9', extra: 'After Hours'),
      );
    },
  );

  test(
    'several artists with pages are chips; one that has none is left out',
    () {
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
      final row = rowOf(
        _menu(_facts(TrackSourceState.available, links)),
        MenuItemId.goArtist,
      );
      expect(row.chips.map((c) => c.label), ['A', 'C']);
      expect(row.chips.first.action, const MenuAction.go('/a', extra: 'A'));
    },
  );

  testWidgets(
    'copy and open hand the link to the app, the row says the source',
    (tester) async {
      final spec = _menu(
        _facts(TrackSourceState.available, _full, name: 'Audius'),
      );
      final copy = rowOf(spec, MenuItemId.copyLink);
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
      await (copy.action! as RunAction).run(context);
      await (open.action! as RunAction).run(context);
      expect(_copied, [_web]);
      expect(_opened, [_web]);
    },
  );

  test('a removed plugin shows copy/open disabled when a link is known and keeps library enabled', () {
    final spec = _menu(
      _facts(TrackSourceState.removed, _plainLink),
      inLibrary: true,
    );
    expect(_ids(spec), [
      [MenuItemId.goAlbum, MenuItemId.goArtist],
      [MenuItemId.lyrics],
      _actions,
      [MenuItemId.copyLink, MenuItemId.openOnSource],
    ]);
    expect(rowOf(spec, MenuItemId.copyLink).enabled, isFalse);
    expect(rowOf(spec, MenuItemId.copyLink).action, isNull);
    expect(rowOf(spec, MenuItemId.openOnSource).enabled, isFalse);
    expect(rowOf(spec, MenuItemId.openOnSource).action, isNull);
    expect(rowOf(spec, MenuItemId.library).enabled, isTrue);
    expect(rowOf(spec, MenuItemId.library).title, 'Remove from library');
    expect(spec.queueIds, isEmpty);
    expect(spec.header.note, 'Plugin removed · Audius');

    // Fallback to remote.webUrl when port links are null.
    final fallback = _menu(
      _facts(TrackSourceState.removed, null),
      webUrl: _web,
    );
    expect(rowOf(fallback, MenuItemId.copyLink).enabled, isFalse);
    expect(rowOf(fallback, MenuItemId.openOnSource).enabled, isFalse);

    // No link known at all -> link rows stay out.
    final none = _menu(_facts(TrackSourceState.removed, _noLink));
    expect(hasRow(none, MenuItemId.copyLink), isFalse);
    expect(hasRow(none, MenuItemId.openOnSource), isFalse);
  });

  test(
    'cloud row in library gets Library go-to and Remove, never web links',
    () {
      final spec = _menu(null, isCloud: true, inLibrary: true);
      expect(_ids(spec), [
        [MenuItemId.goAlbum, MenuItemId.goArtist],
        [MenuItemId.lyrics],
        _actions,
      ]);
      expect(hasRow(spec, MenuItemId.copyLink), isFalse);
      expect(hasRow(spec, MenuItemId.openOnSource), isFalse);
      expect(hasRow(spec, MenuItemId.radio), isFalse);
      expect(rowOf(spec, MenuItemId.library).title, 'Remove from library');
    },
  );

  test('cloud row not in library gets no go-to, no web links, and Add row', () {
    final spec = _menu(null, isCloud: true, inLibrary: false);
    expect(_ids(spec), [
      [MenuItemId.lyrics],
      _actions,
    ]);
    expect(hasRow(spec, MenuItemId.goAlbum), isFalse);
    expect(hasRow(spec, MenuItemId.goArtist), isFalse);
    expect(hasRow(spec, MenuItemId.copyLink), isFalse);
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
    expect(hasRow(outSpec, MenuItemId.goAlbum), isFalse);
    expect(hasRow(outSpec, MenuItemId.goArtist), isFalse);
    expect(hasRow(outSpec, MenuItemId.copyLink), isFalse);
    expect(hasRow(outSpec, MenuItemId.openOnSource), isFalse);
    expect(outSpec.header.note, 'Navidrome · 3:20');

    final inSpec = _menu(
      _facts(TrackSourceState.removed, _plainLink, name: 'Audius'),
      isCloud: true,
      inLibrary: true,
    );
    expect(hasRow(inSpec, MenuItemId.copyLink), isFalse);
    expect(hasRow(inSpec, MenuItemId.openOnSource), isFalse);
    expect(inSpec.queueIds, [TrackId(1)]);
    expect(inSpec.header.note, 'Navidrome · 3:20');
  });

  test('a locked source: no footer, shows only the source name', () {
    final spec = _menu(_facts(TrackSourceState.locked, _full));
    expect(spec.queueIds, isEmpty);
    expect(spec.header.note, 'Audius · 3:20');
    expect(hasRow(spec, MenuItemId.select), isTrue);
  });

  test('an old row without ids has no go-to rows when not in library', () {
    final spec = _menu(_facts(TrackSourceState.available, _oldRow));
    expect(hasRow(spec, MenuItemId.goArtist), isFalse);
    expect(hasRow(spec, MenuItemId.goAlbum), isFalse);
    expect(hasRow(spec, MenuItemId.copyLink), isTrue);
  });

  test('a song without a usable link has no link rows', () {
    final spec = _menu(_facts(TrackSourceState.available, _noLink));
    expect(hasRow(spec, MenuItemId.copyLink), isFalse);
    expect(hasRow(spec, MenuItemId.openOnSource), isFalse);
    expect(hasRow(spec, MenuItemId.goArtist), isTrue);
  });

  test('a port that failed drops both linked groups and still opens', () {
    final spec = _menu(_facts(TrackSourceState.available, null));
    expect(_ids(spec), [
      [MenuItemId.lyrics],
      _actions,
    ]);
    expect(spec.queueIds, [TrackId(1)]);
  });

  test('the favourite row follows the state', () {
    final on = rowOf(
      _menu(_facts(TrackSourceState.available, _full), favorite: true),
      MenuItemId.favorite,
    );
    expect(on.icon, KIcons.heartFilled);
    expect(on.title, 'Remove from favorites');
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

        // Open menu while outside library: shows Add to favorites + Add to library.
        final firstMenu = openSongMenu(ctx, info);
        await tester.pumpAndSettle();
        expect(find.text('Add to favorites'), findsOneWidget);
        expect(find.text('Add to library'), findsOneWidget);
        expect(find.text('Remove from library'), findsNothing);

        // Tap heart: closes menu (no stale Add to library alongside Remove from favorites),
        // and DB trigger adds the song to the Library.
        await tester.tap(find.text('Add to favorites'));
        await tester.pumpAndSettle();

        expect(find.text('Add to library'), findsNothing);
        expect(find.text('Remove from favorites'), findsNothing);
        await firstMenu;
        expect(
          await container.read(libraryMembershipProvider).inLibraryOf([id]),
          {id},
        );
        expect(await FavoritesRepository(db).watchIds().first, contains(id));

        // Re-opening reflects Library membership; tapping Remove from favorites
        // closes the menu and opens the un-heart confirmation dialog.
        final secondMenu = openSongMenu(ctx, info);
        await tester.pumpAndSettle();
        expect(find.text('Remove from favorites'), findsOneWidget);
        expect(find.text('Remove from library'), findsOneWidget);
        expect(find.text('Add to library'), findsNothing);
        expect(find.text('Go to album'), findsOneWidget);

        await tester.tap(find.text('Remove from favorites'));
        await tester.pumpAndSettle();
        expect(find.text('Remove from Favorites?'), findsOneWidget);
        expect(find.text('Go to album'), findsNothing);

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
        await tester.tap(find.text('Remove from favorites'));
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
        await tester.tap(find.text('Remove from favorites'));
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

        // Song is already in Library and not yet favorited: tapping Add to
        // favorites keeps the menu open with its live heart row.
        final menu = openSongMenu(ctx, r1Info);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add to favorites'));
        await tester.pumpAndSettle();
        expect(find.text('Remove from favorites'), findsOneWidget);
        expect(find.text('Remove from library'), findsOneWidget);

        // Un-favoriting with box ON from that still-open menu pops the menu and
        // leaves Undo hit-testable with nothing closed by hand.
        await tester.tap(find.text('Remove from favorites'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(SelectionRow));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(KDestructiveButton));
        await tester.pumpAndSettle();

        expect(find.text('Remove from library'), findsNothing);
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

        // Tap Remove from library through the real menu.
        final removeMenu = openSongMenu(ctx, r1Info);
        await tester.pumpAndSettle();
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

    test('a page row has one slot, right after the first group, always', () {
      for (final facts in [
        _facts(TrackSourceState.available, _full),
        _facts(TrackSourceState.removed, _plainLink),
        _facts(TrackSourceState.locked, _full),
        _facts(TrackSourceState.available, _oldRow),
        _facts(TrackSourceState.available, null),
      ]) {
        final spec = withSongPageRows(
          _menu(facts, inLibrary: true),
          playlistGroup: [remove],
        );
        expect(_ids(spec)[0], [MenuItemId.goAlbum, MenuItemId.goArtist]);
        expect(_ids(spec)[1], [MenuItemId.playlistRemove]);
      }
    });

    test('the Now Playing choices leave Select and the footer out', () {
      final spec = withSongPageRows(
        _menu(_facts(TrackSourceState.available, _full)),
        selectRow: false,
        queueButtons: false,
      );
      expect(hasRow(spec, MenuItemId.select), isFalse);
      expect(spec.queueIds, isEmpty);
    });
  });
}
