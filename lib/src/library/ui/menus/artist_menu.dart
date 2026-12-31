import 'package:hilody_ui/hilody_ui.dart';

import '../../../media/domain/library_keys.dart';
import '../../../media/domain/play_context.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/ask_ai_target.dart';
import '../../domain/browse/browse_items.dart';
import '../../domain/browse/menu_targets.dart';
import '../../domain/membership/library_membership.dart';
import '../../domain/playlists/playlist_models.dart';
import '../../state/custom_cover_providers.dart' show CustomCoverKind;
import '../browse/library_labels.dart';
import '../covers/pick_custom_cover.dart';
import '../library_locations.dart';
import 'copy_menu.dart';
import 'favorite_all.dart';
import 'go_to_menu.dart';
import 'link_rows.dart';
import 'menu_items.dart';
import 'menu_layout.dart';
import 'menu_model.dart';
import 'menu_origin.dart';

/// Everything the menu of one artist shows, loaded before it opens.
class ArtistMenuData {
  const ArtistMenuData({
    required this.artist,
    required this.key,
    required this.albums,
    required this.ids,
    required this.folders,
    this.kinds,
  });

  final ArtistSummary artist;
  final ArtistKey key;

  /// Own albums and the ones the artist appears on.
  final ArtistAlbums albums;

  /// The tracks Play and the queue buttons take.
  final List<TrackId> ids;
  final List<FolderRef> folders;

  /// Local vs remote track counts for this artist; null when not loaded.
  final SongKinds? kinds;
}

/// Menu of an artist in the fixed group order.
///
/// Folders live in "Đi tới"; "Albums by artist ›" lives in Advanced › A1 Source
/// with two headed sections (Albums / Appears on).
MenuSpec buildArtistMenu(ArtistMenuData data, MenuOrigin origin, MenuEnv env) {
  final l10n = env.l10n;
  final artist = data.artist;
  final own = origin is OwnOrigin;
  final pages = <String, MenuPageSpec>{};

  MenuItemSpec albumRow(AlbumSummary a, int index, String section) =>
      MenuItemSpec(
        MenuItemId.link,
        key: ('albums', section, index),
        icon: KIcons.album,
        title: a.title,
        subtitle: [
          if (a.year != null) '${a.year}',
          l10n.librarySongCount(a.trackCount),
        ].join(' · '),
        action: MenuAction.go(_albumLocation(a)),
        cover: MenuCover(a.key, a.coverKey),
      );
  final ownAlbums = [
    for (final a in data.albums.allOwn)
      if (AlbumKey.decode(a.key) != null) a,
  ];
  final appearsAlbums = [
    for (final a in data.albums.appears)
      if (AlbumKey.decode(a.key) != null) a,
  ];
  MenuItemSpec? artistAlbumsRow;
  if (ownAlbums.isNotEmpty || appearsAlbums.isNotEmpty) {
    final albumSubtitle = [
      if (ownAlbums.isNotEmpty) l10n.libraryAlbumCount(ownAlbums.length),
      if (appearsAlbums.isNotEmpty)
        l10n.libraryMenuAppearsCount(appearsAlbums.length),
    ].join(' · ');
    pages['albums'] = MenuPageSpec(
      title: l10n.libraryAlbumsOf(artist.name),
      groups: [
        if (ownAlbums.isNotEmpty)
          [for (final (i, a) in ownAlbums.indexed) albumRow(a, i, 'own')],
        if (appearsAlbums.isNotEmpty)
          [
            for (final (i, a) in appearsAlbums.indexed)
              albumRow(a, i, 'appears'),
          ],
      ],
      groupTitles: [
        if (ownAlbums.isNotEmpty) l10n.libraryTabAlbums,
        if (appearsAlbums.isNotEmpty) l10n.libraryAppearsIn,
      ],
    );
    artistAlbumsRow = MenuItemSpec(
      MenuItemId.goAlbum,
      icon: KIcons.albums,
      title: l10n.libraryMenuArtistAlbums,
      subtitle: albumSubtitle,
      page: 'albums',
    );
  }

  final goDestinations = <GoDestination>[
    if (!own)
      GoDestination(
        kind: GoDestKind.artist,
        name: artist.name,
        action: MenuAction.go(LibraryLocations.artist(data.key)),
      ),
    for (final f in data.folders) folderDestination(env, f),
  ];
  final goResult = buildGoToRow(l10n, goDestinations);
  if (goResult.page != null) pages[goToPageKey] = goResult.page!;

  final copyResult = buildCopyRow(l10n, [
    CopyField(kind: CopyFieldKind.artistName, value: artist.name),
  ]);
  if (copyResult.page != null) pages[copyPageKey] = copyResult.page!;

  final context = PlayContext(
    PlayContextKind.artist,
    ref: artist.key,
    label: artist.name,
  );
  final hasRemote = (data.kinds?.remote ?? 0) > 0;
  final aiRow = askAiRow(
    env,
    l10n.libraryMenuAskAiArtist,
    AskAiTarget.artist(artist.key, artist.name),
  );
  final remove = removeRows(
    env,
    data.ids.length,
    kinds: data.kinds,
    ids: data.ids,
    groupName: artist.name,
  );
  // Advanced: A1 Source (Albums by artist ›) · A3 Edit · A4 Remove / Delete.
  final advanced = <List<MenuItemSpec>>[
    if (artistAlbumsRow != null) [artistAlbumsRow],
    [
      soonRow(
        MenuItemId.split,
        KIcons.artistsMany,
        l10n.libraryMenuSplitArtists,
        subtitle: l10n.libraryMenuSplitArtistsNote,
      ),
    ],
    if (remove.isNotEmpty) remove,
  ];

  final playlistAction = MenuAction.addToPlaylist(
    AddToPlaylistRequest(
      tracks: data.ids,
      sourceLabel: l10n.playlistPickerFrom(artist.name),
    ),
  );
  final bar = collectionActionBar(
    ids: data.ids,
    favoriteAddAction: MenuAction.run(
      (ctx) => addAllToFavoritesAndSay(
        ctx,
        (c, _) => addTracksToFavorites(c, data.ids),
      ),
    ),
    playlistAction: playlistAction,
  );

  final contextGroup = playRows(l10n, data.ids, context, own: own);
  final saveGroup = bar != null
      ? const <MenuItemSpec>[]
      : [
          favoriteAllRow(
            l10n,
            enabled: data.ids.isNotEmpty,
            add: (c, _) => addTracksToFavorites(c, data.ids),
          ),
          addToPlaylistRow(
            l10n,
            data.ids,
            l10n.playlistPickerFrom(artist.name),
          ),
        ];
  final itemGroup = <MenuItemSpec>[?aiRow];
  final goCopyGroup = <MenuItemSpec>[?goResult.row, ?copyResult.row];

  return MenuSpec(
    header: MenuHeader(
      image: MenuImage.artist,
      title: artist.name,
      subtitle: l10n.libraryAlbumCount(artist.albumCount),
      note: [
        l10n.librarySongCount(artist.trackCount),
        formatTotalDuration(l10n, artist.durationMs),
      ].join(' • '),
      itemKey: artist.key,
      art: TrackArt.local(coverKey: artist.coverKey, seed: artist.name),
      action: MenuTrailingSpec(
        icon: KIcons.imageEdit,
        tooltip: l10n.coverEditArtistTooltip,
        action: MenuAction.runOver(
          (ctx) => pickCustomCover(
            ctx,
            CustomCoverKind.artist,
            data.key.encode(),
            stacked: true,
          ),
        ),
      ),
    ),
    groups: withAdvanced(
      [contextGroup, saveGroup, itemGroup, goCopyGroup],
      advanced,
      l10n.libraryMenuAdvanced,
    ),
    advanced: advanced,
    pages: pages,
    queueIds: data.ids,
    actionBar: bar,
    favoriteClosesWhenOn: hasRemote,
  );
}

String _albumLocation(AlbumSummary a) {
  final key = AlbumKey.decode(a.key);
  return key == null ? '' : LibraryLocations.album(key);
}

/// Everything the menu of one composer shows, loaded before it opens.
class ComposerMenuData {
  const ComposerMenuData({
    required this.composer,
    required this.key,
    required this.ids,
  });

  final ArtistSummary composer;
  final ArtistKey key;
  final List<TrackId> ids;
}

/// Menu of a composer in the fixed group order.
MenuSpec buildComposerMenu(
  ComposerMenuData data,
  MenuOrigin origin,
  MenuEnv env,
) {
  final l10n = env.l10n;
  final composer = data.composer;
  final own = origin is OwnOrigin;
  final context = PlayContext(
    PlayContextKind.artist,
    ref: composer.key,
    label: composer.name,
  );
  final goResult = buildGoToRow(l10n, [
    if (!own)
      GoDestination(
        kind: GoDestKind.composer,
        name: composer.name,
        action: MenuAction.go(LibraryLocations.composer(data.key)),
      ),
  ]);
  final copyResult = buildCopyRow(l10n, [
    CopyField(kind: CopyFieldKind.composerName, value: composer.name),
  ]);
  final playlistAction = MenuAction.addToPlaylist(
    AddToPlaylistRequest(
      tracks: data.ids,
      sourceLabel: l10n.playlistPickerFrom(composer.name),
    ),
  );
  final bar = collectionActionBar(
    ids: data.ids,
    favoriteAddAction: MenuAction.run(
      (ctx) => addAllToFavoritesAndSay(
        ctx,
        (c, _) => addTracksToFavorites(c, data.ids),
      ),
    ),
    playlistAction: playlistAction,
  );
  final contextGroup = playRows(l10n, data.ids, context, own: own);
  final saveGroup = bar != null
      ? const <MenuItemSpec>[]
      : [
          favoriteAllRow(
            l10n,
            enabled: data.ids.isNotEmpty,
            add: (c, _) => addTracksToFavorites(c, data.ids),
          ),
          addToPlaylistRow(
            l10n,
            data.ids,
            l10n.playlistPickerFrom(composer.name),
          ),
        ];
  final goCopyGroup = <MenuItemSpec>[?goResult.row, ?copyResult.row];
  final spec = MenuSpec(
    header: MenuHeader(
      image: MenuImage.artist,
      title: composer.name,
      subtitle: l10n.libraryInfoComposer,
      note: [
        l10n.librarySongCount(composer.trackCount),
        formatTotalDuration(l10n, composer.durationMs),
      ].join(' • '),
      itemKey: composer.key,
      art: TrackArt.local(coverKey: composer.coverKey, seed: composer.name),
    ),
    groups: [
      if (contextGroup.isNotEmpty) contextGroup,
      if (saveGroup.isNotEmpty) saveGroup,
      if (goCopyGroup.isNotEmpty) goCopyGroup,
    ],
    queueIds: data.ids,
    actionBar: bar,
  );
  return placeMenu(spec, MenuKind.short);
}
