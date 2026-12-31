import 'package:flutter/widgets.dart' show BuildContext;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/database.dart' show SourceKind;
import 'package:hilody/src/library/domain/browse/browse_items.dart';
import 'package:hilody/src/library/domain/browse/folder_tree.dart';
import 'package:hilody/src/library/domain/browse/menu_targets.dart';
import 'package:hilody/src/library/domain/music_folder.dart';
import 'package:hilody/src/library/domain/playlists/playlist_ids.dart';
import 'package:hilody/src/library/domain/playlists/playlist_models.dart';
import 'package:hilody/src/library/state/music_folders_providers.dart';
import 'package:hilody/src/library/ui/folders/folder_locations.dart';
import 'package:hilody/src/library/ui/library_locations.dart';
import 'package:hilody/src/library/ui/menus/album_menu.dart';
import 'package:hilody/src/library/ui/menus/artist_menu.dart';
import 'package:hilody/src/library/ui/menus/copy_menu.dart';
import 'package:hilody/src/library/ui/menus/folder_menu.dart';
import 'package:hilody/src/library/ui/menus/go_to_menu.dart';
import 'package:hilody/src/library/ui/menus/group_menu.dart';
import 'package:hilody/src/library/ui/menus/menu_loaders.dart';
import 'package:hilody/src/library/ui/menus/menu_items.dart';
import 'package:hilody/src/library/ui/menus/menu_layout.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/library/state/menus/online_song_entry.dart';
import 'package:hilody/src/library/ui/menus/online_song_menu_spec.dart';
import 'package:hilody/src/library/ui/menus/selection_menu.dart';
import 'package:hilody/src/library/ui/menus/song_menu.dart';
import 'package:hilody/src/library/ui/playlists/menu/favorites_menu_spec.dart';
import 'package:hilody/src/library/ui/playlists/menu/playlist_menu_spec.dart';
import 'package:hilody/src/library/ui/playlists/page/playlist_entry_menu.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/media/domain/track_art.dart';
import 'package:hilody/src/library/ui/menus/song_menu_header.dart';
import 'package:hilody/src/library/ui/menus/web_link_rows.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/ui/menus/browse_song_menu.dart';
import 'package:hilody/src/online/ui/menus/online_card_menu.dart';
import 'package:hilody/src/online/ui/menus/online_page_menu.dart';
import 'package:hilody/src/online/ui/menus/online_song_menu.dart';
import 'package:hilody/src/platform/state/file_manager_provider.dart';
import 'package:hilody_ui/hilody_ui.dart' show KIcons;
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart' show Locale;

import 'menu_fakes.dart';
import 'menu_fixtures.dart';

void _expectGroupInvariants(
  MenuSpec spec, {
  required bool expectBar,
  String? name,
}) {
  // 1. No "coming soon" rows on root.
  for (final g in spec.groups) {
    for (final row in g) {
      expect(
        row.soon,
        isFalse,
        reason: '$name root row ${row.id} must not be coming soon',
      );
    }
  }
  // 2. Root rows in display order.
  final ids = rowIds(spec.groups);
  // Expectations are independent of the enum order used by placeMenu.
  final expected = switch (name) {
    'L' || 'R' => <MenuItemId>[.lyrics, .select, .goTo, .edit],
    'E' => <MenuItemId>[
      .playlistRemove,
      .playlistMove,
      .lyrics,
      .select,
      .goTo,
    ],
    'Q' => <MenuItemId>[.removeFromQueue, .lyrics, .select, .goTo, .edit],
    'N' => <MenuItemId>[.translate, .goTo, .copy, .edit, .hide],
    'B' => <MenuItemId>[.play, .shuffle, .goTo, .edit],
    'S' => <MenuItemId>[.play, .shuffle, .goAlbum, .goTo],
    'D' => <MenuItemId>[.play, .shuffle, .playDirect, .goTo],
    'P' => <MenuItemId>[.play, .shuffle, .playlistEdit, .goTo],
    'Favorites' => <MenuItemId>[.play, .shuffle, .playlistSaveAs, .goTo],
    'X' => <MenuItemId>[.play, .shuffle, .edit, .hide],
    'Genre' ||
    'Language' ||
    'Composer' => <MenuItemId>[.play, .shuffle, .goTo, .copy],
    'O' => <MenuItemId>[.library, .radio, .goTo, .copy, .openOnSource],
    'C' => <MenuItemId>[.goTo, .copy, .libraryRemove],
    _ => fail('Missing expected root rows for $name'),
  };
  expect(ids, expected, reason: name);
  // 3. Go to and Copy share one card when both are present.
  final goGroup = spec.groups.indexWhere(
    (g) => g.any((r) => r.id == MenuItemId.goTo),
  );
  final copyGroup = spec.groups.indexWhere(
    (g) => g.any((r) => r.id == MenuItemId.copy),
  );
  if (goGroup >= 0 && copyGroup >= 0) {
    expect(
      goGroup,
      copyGroup,
      reason: '$name Go to and Copy must share one group',
    );
  }
  // 4. Action bar presence/absence.
  if (expectBar) {
    expect(spec.actionBar, isNotNull, reason: '$name must have actionBar');
  } else {
    expect(spec.actionBar, isNull, reason: '$name must not have actionBar');
  }
}

Future<void> _noop(BuildContext _) async {}
Future<bool> _noopOver(BuildContext _) async => false;

MenuSpec _localSong({
  MenuOrigin origin = const MenuOrigin.list(),
  bool trash = false,
  List<String> artists = const ['Miles'],
  List<String> albumArtists = const [],
  String? album = 'Blue',
  String? folder = 'Blue',
  bool canReveal = true,
}) => buildSongMenu(
  SongMenuData(
    info: trackInfo(artists: artists, album: album),
    links: trackLinks(
      artists: artists,
      albumArtists: albumArtists,
      album: album,
      folder: folder,
    ),
    favorite: false,
    selected: false,
    openLyrics: _noopOver,
  ),
  origin,
  env(trash: trash, canReveal: canReveal),
);

BrowseSongActions _browseActions() => BrowseSongActions(
  setFavorite: (_, {required on}) async {},
  addToPlaylist: (_) async => false,
  addToLibrary: _noop,
  removeFromLibrary: _noop,
  playNext: () {},
  enqueue: () {},
);

BrowseLibraryState _libraryState(bool? inLibrary) => switch (inLibrary) {
  true => BrowseLibraryState.inside,
  false => BrowseLibraryState.outside,
  null => BrowseLibraryState.unknown,
};

MenuHeader _browseHeader(String title) => songMenuHeader(
  l10n,
  title: title,
  art: const TrackArt.local(coverKey: null, seed: 's'),
  remote: true,
);

MenuSpec _onlineBrowseSong({
  bool? favorite = false,
  BrowseLibraryState? library,
  bool? inLibrary = false,
}) => buildBrowseSongMenu(
  l10n: l10n,
  header: _browseHeader('Starboy'),
  goTo: [
    for (final name in ['The Weeknd', 'Daft Punk'])
      GoDestination(
        kind: GoDestKind.artist,
        name: name,
        action: MenuAction.run(_noop),
      ),
  ],
  copy: songCopyFields(
    title: 'Starboy',
    artist: 'The Weeknd, Daft Punk',
    album: 'Starboy',
    webLink: 'https://audius.co/weeknd/starboy',
    sourceName: 'Audius',
  ),
  favorite: favorite,
  library: library ?? _libraryState(inLibrary),
  actions: _browseActions(),
  source: [
    const MenuItemSpec(MenuItemId.radio, icon: KIcons.startRadio, title: 'R'),
    openOnSourceRow(l10n, sourceName: 'Audius', open: _noop),
  ],
);

MenuSpec _cloudBrowseSong({bool? inLibrary = true, bool? favorite = false}) =>
    buildBrowseSongMenu(
      l10n: l10n,
      header: _browseHeader('Ocean Eyes'),
      goTo: [
        for (final (kind, name) in [
          (GoDestKind.album, 'dont smile at me'),
          (GoDestKind.artist, 'Billie Eilish'),
        ])
          GoDestination(kind: kind, name: name, action: MenuAction.run(_noop)),
      ],
      copy: songCopyFields(
        title: 'Ocean Eyes',
        artist: 'Billie Eilish',
        album: 'dont smile at me',
        includeArtistTitle: false,
      ),
      favorite: favorite,
      library: _libraryState(inLibrary),
      actions: _browseActions(),
    );

MenuSpec _remoteTrackMenu({
  TrackSourceState state = TrackSourceState.available,
  bool inLibrary = true,
  bool isCloud = false,
}) => buildOnlineSongMenuSpec(
  info: TrackInfo(
    id: TrackId(9),
    title: 'Blinding Lights',
    status: TrackAvailability.remote,
    relPath: 'r1',
    artist: 'The Weeknd',
    album: 'After Hours',
    durationMs: 200000,
    remote: isCloud
        ? null
        : const RemoteTrackInfo(
            sourceId: 2,
            installId: 'audius',
            locator: 'r1',
            webUrl: 'https://audius.co/weeknd/blinding-lights',
          ),
    cloudSourceUid: isCloud ? 'nav-1' : null,
    cloudSourceKind: isCloud ? SourceKind.subsonic : null,
  ),
  trackLinks: trackLinks(
    artists: const ['The Weeknd'],
    album: 'After Hours',
    folder: null,
    sourceName: isCloud ? 'Navidrome' : 'Audius',
  ),
  favorite: false,
  selected: false,
  inLibrary: inLibrary,
  openLyrics: _noopOver,
  facts: isCloud
      ? null
      : OnlineMenuFacts(
          state: state,
          sourceName: 'Audius',
          links: const OnlineSongLinks(
            artists: [
              OnlineTextPiece(
                'The Weeknd',
                place: OnlinePlace(location: '/online/a/1', name: 'The Weeknd'),
              ),
            ],
            album: OnlineAlbum(
              'After Hours',
              place: OnlinePlace(location: '/online/al/1', name: 'After Hours'),
            ),
            webLink: 'https://audius.co/weeknd/blinding-lights',
          ),
          openLink: (_, _) async {},
        ),
  origin: const MenuOrigin.list(),
  env: env(),
);

PlaylistDetail _playlistDetail({bool favorites = false}) => PlaylistDetail(
  summary: PlaylistSummary(
    id: favorites ? 0 : 1,
    uid: favorites ? PlaylistUids.favorites : 'pl-1',
    name: favorites ? 'Favorites' : 'Chill',
    description: '',
    isFavorites: favorites,
    trackCount: 2,
    durationMs: 360000,
    createdAt: 1000,
    updatedAt: 1000,
    autoCovers: const [],
  ),
  entries: [
    PlaylistEntryView(
      id: 1,
      uid: 'e1',
      info: trackInfo(id: 1, title: 'One'),
    ),
    PlaylistEntryView(
      id: 2,
      uid: 'e2',
      info: trackInfo(id: 2, title: 'Two'),
    ),
  ],
);

void main() {
  setUpAll(() => initializeDateFormatting('en'));

  group('fixed group order and action bar across all menu sources', () {
    test('every song and collection menu obeys fixed group order and action bar rules', () {
      final lSpec = _localSong();
      final oSpec = _onlineBrowseSong();
      final cSpec = _cloudBrowseSong(inLibrary: true);
      final rSpec = _remoteTrackMenu();
      final bSpec = buildAlbumMenu(
        AlbumMenuData(
          album: albumSummary('Blue', 'Miles', tracks: 3),
          key: albumKeyOf('Blue', 'Miles'),
          owners: [artistRef('Miles')],
          ids: trackIds(3),
          folders: [folderRef('Blue')],
          kinds: (local: 3, remote: 0),
        ),
        const MenuOrigin.list(),
        env(),
      );
      final sSpec = buildArtistMenu(
        ArtistMenuData(
          artist: const ArtistSummary(
            key: 'k',
            name: 'Miles',
            trackCount: 3,
            albumCount: 1,
            durationMs: 600000,
            coverKey: null,
          ),
          key: ArtistKey(groupKey('Miles')),
          albums: ArtistAlbums(
            own: [albumSummary('Blue', 'Miles')],
            appears: const [],
          ),
          ids: trackIds(3),
          folders: [folderRef('Blue')],
          kinds: (local: 3, remote: 0),
        ),
        const MenuOrigin.list(),
        env(),
      );
      final pSpec = buildPlaylistMenu(
        _playlistDetail(),
        env(),
        onOwnPage: false,
        desktop: false,
      );
      final favSpec = buildFavoritesMenu(
        _playlistDetail(favorites: true),
        env(),
        onOwnPage: false,
        desktop: false,
        today: DateTime(2026, 12, 20),
      );
      final eSpec = withSongPageRows(
        lSpec,
        l10n: l10n,
        playlistGroup: playlistEntryMenuGroup(
          l10n,
          isFavorites: false,
          canStep: true,
          isFirst: false,
          isLast: false,
          onStep: (_) {},
          onRemove: _noop,
        ),
      );
      final dSpec = buildFolderMenu(
        FolderMenuData(
          folder: LocalFolderRoot(musicFolder),
          key: 'Jazz',
          name: 'Jazz',
          ids: trackIds(4),
          directIds: trackIds(2),
          subfolders: 1,
          durationMs: 600000,
        ),
        const MenuOrigin.list(),
        env(),
      );
      final xSpec = buildSelectionMenu(
        SelectionMenuData(
          ids: trackIds(3),
          durationMs: 500000,
          allFavorite: false,
          kinds: (local: 3, remote: 0),
        ),
        env(),
      );
      final qSpec = withSongPageRows(
        _localSong(),
        l10n: l10n,
        kind: MenuKind.queueSong,
        leadingGroup: [
          MenuItemSpec(
            MenuItemId.playThis,
            icon: KIcons.play,
            title: l10n.playbackRowPlay,
          ),
          MenuItemSpec(
            MenuItemId.playNext,
            icon: KIcons.playlistPlay,
            title: l10n.playbackRowMoveUpNext,
          ),
        ],
        tailGroup: [
          MenuItemSpec(
            MenuItemId.removeFromQueue,
            icon: KIcons.remove,
            title: l10n.playbackRemoveFromQueue,
          ),
        ],
      );
      final nSpec = withSongPageRows(
        _localSong(),
        l10n: l10n,
        selectRow: false,
        kind: MenuKind.nowPlaying,
        leadingGroup: [
          MenuItemSpec(
            MenuItemId.sleepTimer,
            icon: KIcons.sleepTimer,
            title: l10n.playbackSleepTimer,
          ),
          MenuItemSpec(
            MenuItemId.translate,
            icon: KIcons.language,
            title: l10n.playbackTranslateLyrics,
          ),
        ],
      );
      final genreSpec = buildGroupMenu(
        GroupMenuData(
          kind: GroupMenuKind.genre,
          key: 'jazz',
          name: 'Jazz',
          ids: trackIds(3),
          albums: [albumSummary('Blue', 'Miles')],
          folders: [folderRef('Jazz')],
          durationMs: 600000,
        ),
        const MenuOrigin.list(),
        env(),
      );
      final langSpec = buildGroupMenu(
        GroupMenuData(
          kind: GroupMenuKind.language,
          key: 'vie',
          name: 'Vietnamese',
          ids: trackIds(3),
          albums: [albumSummary('Blue', 'Miles')],
          folders: [folderRef('Jazz')],
          durationMs: 600000,
        ),
        const MenuOrigin.list(),
        env(),
      );
      final composerSpec = buildComposerMenu(
        ComposerMenuData(
          composer: const ArtistSummary(
            key: 'c1',
            name: 'Trinh Cong Son',
            trackCount: 3,
            albumCount: 1,
            durationMs: 600000,
            coverKey: null,
          ),
          key: ArtistKey(groupKey('Trinh Cong Son')),
          ids: trackIds(3),
        ),
        const MenuOrigin.list(),
        env(),
      );

      for (final spec in [genreSpec, langSpec, composerSpec]) {
        expect(spec.tiles, [
          MenuItemId.playNext,
          MenuItemId.queueAppend,
          MenuItemId.playlist,
        ]);
        expect(spec.advanced, isEmpty);
      }
      for (final (label, spec, bar) in [
        ('L', lSpec, true),
        ('O', oSpec, true),
        ('C', cSpec, true),
        ('R', rSpec, true),
        ('B', bSpec, true),
        ('S', sSpec, true),
        ('P', pSpec, true),
        ('Favorites', favSpec, true),
        ('E', eSpec, true),
        ('D', dSpec, true),
        ('X', xSpec, true),
        ('Q', qSpec, true),
        ('N', nSpec, true),
        ('Genre', genreSpec, true),
        ('Language', langSpec, true),
        ('Composer', composerSpec, true),
      ]) {
        _expectGroupInvariants(spec, expectBar: bar, name: label);
      }

      // A browsed song never has Advanced: removing is the last row outside.
      expect(cSpec.advanced, isEmpty);
      expect(
        rowOf(cSpec, MenuItemId.libraryRemove).title,
        l10n.libraryMenuRemoveFromLibrary,
      );
      final cOut = _cloudBrowseSong(inLibrary: false);
      expect(
        rowOf(cOut, MenuItemId.library).title,
        l10n.libraryMenuAddToLibrary,
      );
      final oIn = _onlineBrowseSong(inLibrary: true);
      expect(oIn.advanced, isEmpty);
      expect(rowIds(oIn.groups), [
        MenuItemId.radio,
        MenuItemId.goTo,
        MenuItemId.copy,
        MenuItemId.openOnSource,
        MenuItemId.libraryRemove,
      ]);

      // Playlist entry in Favorites disables the Favorite bar slot and removes first.
      final eFav = withSongPageRows(
        lSpec,
        l10n: l10n,
        favoriteRow: false,
        playlistGroup: playlistEntryMenuGroup(
          l10n,
          isFavorites: true,
          canStep: false,
          isFirst: true,
          isLast: true,
          onStep: (_) {},
          onRemove: _noop,
        ),
      );
      expect(
        eFav.actionBar!.favoriteDisabledReason,
        l10n.libraryMenuBarAlreadyFavorites,
      );
      expect(eFav.groups.first.single.id, MenuItemId.playlistRemove);
    });
  });

  test('the library row of a browsed song follows its library state', () {
    for (final (state, root, remove) in [
      (BrowseLibraryState.none, null, false),
      (BrowseLibraryState.unknown, false, false),
      (BrowseLibraryState.outside, true, false),
      (BrowseLibraryState.inside, null, true),
    ]) {
      final spec = _onlineBrowseSong(library: state);
      final rows = spec.groups.expand((g) => g);
      expect(
        rows.where((r) => r.id == MenuItemId.library).map((r) => r.enabled),
        [?root],
        reason: '$state root',
      );
      expect(
        rows.where((r) => r.id == MenuItemId.libraryRemove),
        hasLength(remove ? 1 : 0),
        reason: '$state remove',
      );
      expect(spec.advanced, isEmpty, reason: '$state');
      expect(
        spec.favoriteClosesWhenOff,
        state == BrowseLibraryState.outside,
        reason: '$state heart',
      );
    }
  });

  group('Go to consolidated row & sub-page', () {
    test(
      '1 valid destination goes directly with subtitle = name and no sub-page',
      () {
        final spec = _localSong(
          album: null,
          folder: null,
          artists: const ['Miles'],
        );
        final row = rowOf(spec, MenuItemId.goTo);
        expect(row.page, isNull);
        expect(row.title, l10n.libraryMenuGoArtist);
        expect(row.subtitle, 'Miles');
        expect(
          row.action,
          MenuAction.go(LibraryLocations.artist(ArtistKey(groupKey('Miles')))),
        );
      },
    );

    test(
      '>= 2 valid destinations open Go to sub-page in kind order with no chips',
      () {
        final spec = _localSong(
          artists: const ['A', 'B', 'C', 'D'],
          albumArtists: const ['Band'],
          album: 'Blue',
          folder: 'Blue',
        );
        final row = rowOf(spec, MenuItemId.goTo);
        expect(row.page, goToPageKey);
        expect(row.chips, isEmpty);
        final rows = spec.pages[goToPageKey]!.groups.single;
        // 1 album + 4 artists + 1 album artist + 1 folder = 7 rows.
        expect(rows, hasLength(7));
        expect(rows.map((r) => r.title), [
          'Blue',
          'A',
          'B',
          'C',
          'D',
          'Band',
          'Blue',
        ]);
        expect(rows.map((r) => r.subtitle), [
          'Album',
          'Artist',
          'Artist',
          'Artist',
          'Artist',
          'Album artist',
          'Folder',
        ]);
        // Folder row preserves reveal trailing button when canReveal is true.
        expect(rows.last.trailing, isNotNull);
        expect(
          rows.last.action,
          MenuAction.go(
            const FolderLocation(sourceUid: sourceUid, key: 'Blue').path,
          ),
        );
      },
    );

    test('omits current page from Go to (album, artist, folder)', () {
      final onAlbum = _localSong(
        origin: MenuOrigin.album(albumKeyOf('Blue', 'Miles')),
        artists: const ['Miles'],
        folder: null,
      );
      expect(rowOf(onAlbum, MenuItemId.goTo).page, isNull);
      expect(rowOf(onAlbum, MenuItemId.goTo).title, l10n.libraryMenuGoArtist);

      // On the sole artist's own page, that artist is omitted.
      final onArtist = _localSong(
        origin: MenuOrigin.artist(ArtistKey(groupKey('Miles'))),
        artists: const ['Miles'],
        album: 'Blue',
        folder: null,
      );
      expect(rowOf(onArtist, MenuItemId.goTo).page, isNull);
      expect(rowOf(onArtist, MenuItemId.goTo).title, l10n.libraryMenuGoAlbum);
      expect(
        goLocations(onArtist),
        isNot(contains(LibraryLocations.artist(ArtistKey(groupKey('Miles'))))),
      );
    });

    test('missing destination shown dimmed only when sole destination', () {
      final onlyMissing = _localSong(
        album: null,
        artists: const [],
        folder: null,
      );
      final row = rowOf(onlyMissing, MenuItemId.goTo);
      expect(row.enabled, isFalse);
      expect(row.subtitle, l10n.libraryMenuNoAlbum);

      final hasFolder = _localSong(
        album: null,
        artists: const [],
        folder: 'Jazz',
      );
      final folderRow = rowOf(hasFolder, MenuItemId.goTo);
      expect(folderRow.enabled, isTrue);
      expect(folderRow.title, l10n.libraryMenuGoFolder);
      expect(folderRow.trailing, isNotNull);
    });

    test('albumKey with empty title keeps Go to album with fallback name', () {
      final key = albumKeyOf('Unknown', 'Artist');
      final spec = buildSongMenu(
        SongMenuData(
          info: const TrackInfo(
            id: TrackId(1),
            title: 'So What',
            status: TrackAvailability.present,
            relPath: '1.flac',
            album: '',
          ),
          links: TrackLinks(
            albumKey: key,
            albumTitle: '',
            artists: const [],
            albumArtists: const [],
            folder: null,
          ),
          favorite: false,
          selected: false,
        ),
        const MenuOrigin.list(),
        env(),
      );
      final row = rowOf(spec, MenuItemId.goTo);
      expect(row.enabled, isTrue);
      expect(row.title, l10n.libraryMenuGoAlbum);
      expect(row.subtitle, l10n.libraryMenuUntitledAlbum);
      expect(row.action, MenuAction.go(LibraryLocations.album(key)));
    });

    test(
      'Go to summary uses l10n plurals for genre, language, composer, playlist',
      () {
        final result = buildGoToRow(l10n, const [
          GoDestination(
            kind: GoDestKind.genre,
            name: 'Jazz',
            action: MenuAction.go('/g/1'),
          ),
          GoDestination(
            kind: GoDestKind.genre,
            name: 'Pop',
            action: MenuAction.go('/g/2'),
          ),
          GoDestination(
            kind: GoDestKind.language,
            name: 'En',
            action: MenuAction.go('/l/1'),
          ),
          GoDestination(
            kind: GoDestKind.language,
            name: 'Vi',
            action: MenuAction.go('/l/2'),
          ),
          GoDestination(
            kind: GoDestKind.composer,
            name: 'A',
            action: MenuAction.go('/c/1'),
          ),
          GoDestination(
            kind: GoDestKind.composer,
            name: 'B',
            action: MenuAction.go('/c/2'),
          ),
          GoDestination(
            kind: GoDestKind.playlist,
            name: 'P1',
            action: MenuAction.go('/p/1'),
          ),
          GoDestination(
            kind: GoDestKind.playlist,
            name: 'P2',
            action: MenuAction.go('/p/2'),
          ),
        ]);
        expect(
          result.row!.subtitle,
          '2 genres · 2 languages · 2 composers · 2 playlists',
        );
      },
    );
  });

  group('Copy consolidated row & sub-page', () {
    test(
      'local song Copy order: Artist – Title, Title, Artist, Album, File path',
      () {
        final spec = _localSong();
        final row = rowOf(spec, MenuItemId.copy);
        expect(row.page, copyPageKey);
        expect(row.subtitle, 'Title · Artist · Album · Path');
        final rows = spec.pages[copyPageKey]!.groups.single;
        expect(rows.map((r) => r.title), [
          'Miles – So What',
          'So What',
          'Miles',
          'Blue',
          '/home/u/Music/Blue/1.flac',
        ]);
        expect(rows.map((r) => r.action), [
          const MenuAction.copy('Miles – So What'),
          const MenuAction.copy('So What'),
          const MenuAction.copy('Miles'),
          const MenuAction.copy('Blue'),
          const MenuAction.copy('/home/u/Music/Blue/1.flac'),
        ]);
      },
    );

    test('cloud song Copy omits Artist – Title, server path, and link; plugin keeps Artist – Title', () {
      final cloudC = _cloudBrowseSong();
      final cRows = cloudC.pages[copyPageKey]!.groups.single;
      expect(cRows.map((r) => r.title), [
        'Ocean Eyes',
        'Billie Eilish',
        'dont smile at me',
      ]);

      final cloudR = _remoteTrackMenu(isCloud: true);
      final rRows = cloudR.pages[copyPageKey]!.groups.single;
      expect(rRows.map((r) => r.title), [
        'Blinding Lights',
        'The Weeknd',
        'After Hours',
      ]);

      final pluginO = _onlineBrowseSong();
      expect(pluginO.pages[copyPageKey]!.groups.single.map((r) => r.title), [
        'The Weeknd, Daft Punk – Starboy',
        'Starboy',
        'The Weeknd, Daft Punk',
        'Starboy',
        'https://audius.co/weeknd/starboy',
      ]);
    });

    test('removed plugin retains stored webUrl in Copy sub-page', () {
      final removed = _remoteTrackMenu(state: TrackSourceState.removed);
      final rows = removed.pages[copyPageKey]!.groups.single;
      expect(
        rows.map((r) => r.title),
        contains('https://audius.co/weeknd/blinding-lights'),
      );
      expect(
        rows.map((r) => r.action),
        contains(
          const MenuAction.copy('https://audius.co/weeknd/blinding-lights'),
        ),
      );
    });

    test('plugin Copy uses live webLink, falls back to stored webUrl, or omits Link', () {
      MenuSpec build({String? liveUrl, String? storedUrl}) =>
          buildOnlineSongMenuSpec(
            info: TrackInfo(
              id: TrackId(9),
              title: 'Blinding Lights',
              status: TrackAvailability.remote,
              relPath: 'r1',
              artist: 'The Weeknd',
              album: 'After Hours',
              durationMs: 200000,
              remote: RemoteTrackInfo(
                sourceId: 2,
                installId: 'audius',
                locator: 'r1',
                webUrl: storedUrl,
              ),
            ),
            trackLinks: trackLinks(
              artists: const ['The Weeknd'],
              album: 'After Hours',
              folder: null,
              sourceName: 'Audius',
            ),
            favorite: false,
            selected: false,
            inLibrary: true,
            facts: OnlineMenuFacts(
              state: TrackSourceState.available,
              sourceName: 'Audius',
              links: liveUrl == null ? null : OnlineSongLinks(webLink: liveUrl),
              openLink: (_, _) async {},
            ),
            origin: const MenuOrigin.list(),
            env: env(),
          );

      final withLive = build(
        liveUrl: 'https://audius.co/live',
        storedUrl: 'https://audius.co/stored',
      );
      expect(
        withLive.pages[copyPageKey]!.groups.single.last.action,
        const MenuAction.copy('https://audius.co/live'),
      );

      final withStored = build(storedUrl: 'https://audius.co/stored');
      expect(
        withStored.pages[copyPageKey]!.groups.single.last.action,
        const MenuAction.copy('https://audius.co/stored'),
      );

      final withNone = build();
      expect(
        withNone.pages[copyPageKey]!.groups.single.map((r) => r.subtitle),
        isNot(contains(l10n.libraryMenuCopyFieldLinkSource('Audius'))),
      );
    });

    test('1 copyable field copies directly with kind-specific title', () {
      final artist = buildArtistMenu(
        ArtistMenuData(
          artist: const ArtistSummary(
            key: 'k',
            name: 'Miles',
            trackCount: 1,
            albumCount: 0,
            durationMs: 1000,
            coverKey: null,
          ),
          key: ArtistKey(groupKey('Miles')),
          albums: const ArtistAlbums(own: [], appears: []),
          ids: trackIds(1),
          folders: const [],
        ),
        const MenuOrigin.list(),
        env(),
      );
      final row = rowOf(artist, MenuItemId.copy);
      expect(row.page, isNull);
      expect(row.icon, KIcons.copy);
      expect(row.title, 'Copy artist name');
      expect(row.subtitle, 'Miles');
      expect(row.action, const MenuAction.copy('Miles'));

      final playlistCopy = buildCopyRow(l10n, const [
        CopyField(kind: CopyFieldKind.playlistName, value: 'E2E Mine'),
      ]);
      expect(playlistCopy.page, isNull);
      expect(playlistCopy.row!.icon, KIcons.copy);
      expect(playlistCopy.row!.title, 'Copy playlist name');
      expect(playlistCopy.row!.subtitle, 'E2E Mine');

      final composerSpec = buildComposerMenu(
        ComposerMenuData(
          composer: const ArtistSummary(
            key: 'bach',
            name: 'Bach',
            trackCount: 3,
            albumCount: 1,
            durationMs: 600000,
            coverKey: null,
          ),
          key: ArtistKey('bach'),
          ids: trackIds(3),
        ),
        const MenuOrigin.list(),
        env(),
      );
      expect(rowOf(composerSpec, MenuItemId.copy).icon, KIcons.copy);
      expect(composerSpec.header.subtitle, 'Composer');
      expect(composerSpec.header.note, '3 songs • 10 min');
    });

    test('Selection (0 fields) has no Copy row', () {
      final spec = buildSelectionMenu(
        SelectionMenuData(
          ids: trackIds(2),
          durationMs: 1000,
          allFavorite: false,
        ),
        env(),
      );
      expect(hasRow(spec, MenuItemId.copy), isFalse);
      expect(hasRow(spec, MenuItemId.goTo), isFalse);
    });
  });

  group('Action bar disabled reasons & platform capability labels', () {
    test('disabled slots keep their slot with explicit reasons', () {
      expect(
        _onlineBrowseSong(favorite: null).actionBar!.favoriteDisabledReason,
        l10n.libraryMenuBarStatusUnknown,
      );
      // A browsed song has no Select at all.
      for (final spec in [_onlineBrowseSong(), _cloudBrowseSong()]) {
        expect(hasRow(spec, MenuItemId.select), isFalse);
      }
      final unread = _cloudBrowseSong(favorite: null).actionBar!;
      expect(unread.favoriteDisabledReason, l10n.libraryMenuBarStatusUnknown);
      expect(unread.favoriteToggle, isNull);
      final folder = buildFolderMenu(
        FolderMenuData(
          folder: LocalFolderRoot(musicFolder),
          key: 'Jazz',
          name: 'Jazz',
          ids: trackIds(2),
          directIds: trackIds(2),
          subfolders: 0,
          durationMs: 1000,
        ),
        const MenuOrigin.list(),
        env(),
      );
      expect(
        folder.actionBar!.favoriteDisabledReason,
        l10n.libraryMenuBarNoFavoriteFolder,
      );
    });

    test('song menus hide both unavailable deletion variants', () {
      for (final trash in [true, false]) {
        final spec = _localSong(trash: trash);
        expect(hasRow(spec, MenuItemId.delete), isFalse);
        expect(rowOf(spec, MenuItemId.hide).active, isTrue);
      }
    });

    test('Queue move-up-next wording in English and Vietnamese', () {
      final en = lookupAppLocalizations(const Locale('en'));
      final vi = lookupAppLocalizations(const Locale('vi'));
      expect(en.playbackRowMoveUpNext, 'Move up next');
      expect(vi.playbackRowMoveUpNext, 'Đưa lên tiếp theo');
      expect(en.libraryMenuPlayNext, 'Play next');
      expect(vi.libraryMenuPlayNext, 'Phát tiếp theo');
    });
  });

  group('regression checks', () {
    test(
      'menuArtistsOf returns all eligible artists and skips ownArtistId',
      () {
        const card = OnlineCard(
          kind: OnlineCardKind.track,
          id: '1',
          title: 'Collab',
          artists: [
            CardRef(id: 'a1', name: 'One'),
            CardRef(id: '', name: 'NoId'),
            CardRef(id: 'a2', name: 'Two'),
            CardRef(id: 'a3', name: 'Three'),
          ],
        );
        const caps = OnlineCapabilities(artist: true);
        expect(menuArtistsOf(card, caps).map((a) => a.id), ['a1', 'a2', 'a3']);
        expect(menuArtistsOf(card, caps, ownArtistId: 'a1').map((a) => a.id), [
          'a2',
          'a3',
        ]);
        expect(
          menuArtistsOf(card, const OnlineCapabilities(artist: false)),
          isEmpty,
        );
      },
    );

    test('loadMenuEnv normalizes trailing slashes on root paths and sets trash from FileManager', () async {
      final container = ProviderContainer(
        overrides: [
          fileManagerProvider.overrideWithValue(
            FakeFileManager(canReveal: true, canTrash: true),
          ),
          musicFoldersProvider.overrideWith(
            (_) => Stream.value([
              MusicFolder(
                sourceId: 7,
                sourceUid: 'u7',
                name: 'Music',
                root: '/home/u/Music///',
                volume: musicFolder.volume,
              ),
            ]),
          ),
        ],
      );
      addTearDown(container.dispose);

      final loaded = await loadMenuEnv(container, l10n);
      expect(loaded.trash, isTrue);
      expect(
        loaded.pathOf(
          const FolderRef(
            sourceId: 7,
            sourceUid: 'u7',
            folderKey: 'Jazz/Blue',
            name: 'Blue',
            songCount: 1,
          ),
        ),
        '/home/u/Music/Jazz/Blue',
      );
    });
  });

  group('cards and page ⋮', () {
    const keeps = [
      MenuItemSpec(MenuItemId.keepOffline, icon: KIcons.play, title: 'K1'),
      MenuItemSpec(MenuItemId.keepOffline, icon: KIcons.play, title: 'K2'),
    ];
    final artist = GoDestination(
      kind: GoDestKind.artist,
      name: 'The Weeknd',
      action: MenuAction.run(_noop),
    );
    final copy = albumCopyFields(title: 'After Hours', artist: 'The Weeknd');

    MenuSpec page(
      MenuKind kind, {
      List<MenuItemSpec> keep = const [],
      bool play = true,
      bool hasSongs = true,
    }) => buildOnlinePageMenu(
      l10n,
      kind: kind,
      header: _browseHeader('After Hours'),
      sourceName: 'Audius',
      saved: false,
      play: play ? () {} : null,
      shuffle: () {},
      hasSongs: hasSongs,
      library: _noop,
      keep: keep,
      save: _noop,
      radio: kind == MenuKind.onlinePage ? (subtitle: 'r', run: _noop) : null,
      goTo: [artist],
      copy: copy,
      openLink: kind == MenuKind.onlinePage ? _noop : null,
    );

    test('a plugin page keeps play, library, radio and Go to outside', () {
      final spec = page(MenuKind.onlinePage);
      expect(rowIds(spec.groups), [
        MenuItemId.play,
        MenuItemId.shuffle,
        MenuItemId.library,
        MenuItemId.radio,
        MenuItemId.goTo,
      ]);
      expect(rowIds(spec.advanced), [
        MenuItemId.playlistSaveAs,
        MenuItemId.copy,
        MenuItemId.openOnSource,
      ]);
    });

    test('a cloud page with two Keep rows shows both outside', () {
      final spec = page(MenuKind.cloudPage, keep: keeps);
      expect(rowIds(spec.groups), [
        MenuItemId.play,
        MenuItemId.shuffle,
        MenuItemId.library,
        MenuItemId.keepOffline,
        MenuItemId.keepOffline,
      ]);
      expect(rowIds(spec.advanced), [
        MenuItemId.playlistSaveAs,
        MenuItemId.goTo,
        MenuItemId.copy,
      ]);
    });

    test('a cloud card with two Keep rows puts them under Advanced', () {
      final spec = onlineCollectionMenu(
        l10n,
        kind: MenuKind.onlineCard,
        header: _browseHeader('After Hours'),
        first: playRows(
          l10n,
          trackIds(1),
          const PlayContext(PlayContextKind.album),
        ),
        library: _noop,
        keep: keeps,
        save: _noop,
        goTo: [artist],
        copy: copy,
      );
      expect(rowIds(spec.groups), [
        MenuItemId.play,
        MenuItemId.shuffle,
        MenuItemId.library,
        MenuItemId.playlistSaveAs,
        MenuItemId.goTo,
      ]);
      expect(rowIds(spec.advanced), [
        MenuItemId.keepOffline,
        MenuItemId.keepOffline,
        MenuItemId.copy,
      ]);
    });

    test('a page with no Play button offers Shuffle only, and a page with '
        'no song dims both', () {
      final noPlay = page(MenuKind.onlinePage, play: false);
      expect(hasRow(noPlay, MenuItemId.play), isFalse);
      expect(rowOf(noPlay, MenuItemId.shuffle).enabled, isTrue);
      final empty = page(MenuKind.onlinePage, hasSongs: false);
      for (final id in [MenuItemId.play, MenuItemId.shuffle]) {
        expect(rowOf(empty, id).enabled, isFalse);
        expect(rowOf(empty, id).subtitle, l10n.libraryNothingToPlay);
      }
    });
  });
}
