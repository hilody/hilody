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
import '../edit/tag_editor.dart';
import '../library_locations.dart';
import 'copy_menu.dart';
import 'favorite_all.dart';
import 'go_to_menu.dart';
import 'link_rows.dart';
import 'menu_items.dart';
import 'menu_model.dart';
import 'menu_origin.dart';

/// Everything the menu of one album shows, loaded before it opens.
class AlbumMenuData {
  const AlbumMenuData({
    required this.album,
    required this.key,
    this.owners = const [],
    required this.ids,
    required this.folders,
    this.kinds,
    this.canEdit = true,
    this.editIds,
    this.keep = const [],
  });

  final AlbumSummary album;
  final AlbumKey key;

  /// Distinct owners of the album in tag position order; empty for Various
  /// Artists albums or albums without an owner row.
  final List<ArtistRef> owners;

  /// The album's tracks in track order.
  final List<TrackId> ids;
  final List<FolderRef> folders;

  /// Local vs remote track counts in this album; null when not loaded.
  final SongKinds? kinds;

  /// Whether any song of the album can be edited.
  final bool canEdit;

  /// The album's songs as they are when the edit row is chosen; [ids] when
  /// null.
  final Future<List<TrackId>> Function()? editIds;

  /// Rows of the extension for this album, in the save group.
  final List<MenuItemSpec> keep;
}

/// Menu of an album in the fixed group order.
///
/// On the album's own page ([OwnOrigin]) there is no "Go to album" destination
/// and no Play / Shuffle (the page has those buttons).
MenuSpec buildAlbumMenu(AlbumMenuData data, MenuOrigin origin, MenuEnv env) {
  final l10n = env.l10n;
  final album = data.album;
  final own = origin is OwnOrigin;

  final goDestinations = <GoDestination>[
    if (!own)
      GoDestination(
        kind: GoDestKind.album,
        name: album.title,
        action: MenuAction.go(LibraryLocations.album(data.key)),
      ),
    if (album.isVa)
      GoDestination.missing(
        kind: GoDestKind.artist,
        reason: l10n.libraryVariousArtists,
      )
    else if (data.owners.isEmpty)
      GoDestination.missing(
        kind: GoDestKind.artist,
        reason: l10n.libraryMenuNoArtist,
      )
    else
      for (final o in data.owners)
        GoDestination(
          kind: GoDestKind.artist,
          name: o.name,
          action: MenuAction.go(LibraryLocations.artist(o.key)),
        ),
    for (final f in data.folders) folderDestination(env, f),
  ];
  final goResult = buildGoToRow(l10n, goDestinations);

  final artistName = album.isVa ? l10n.libraryVariousArtists : album.artist;
  final copyArtist = album.isVa
      ? null
      : (data.owners.isNotEmpty
            ? data.owners.map((o) => o.name).join(', ')
            : album.artist);
  final singleFolderPath = data.folders.length == 1
      ? env.pathOf(data.folders.single)
      : null;
  final copyResult = buildCopyRow(
    l10n,
    albumCopyFields(
      title: album.title,
      artist: copyArtist,
      singleFolderPath: singleFolderPath,
    ),
  );

  final pages = <String, MenuPageSpec>{
    if (goResult.page != null) goToPageKey: goResult.page!,
    if (copyResult.page != null) copyPageKey: copyResult.page!,
  };

  final context = PlayContext(
    PlayContextKind.album,
    ref: album.key,
    label: album.title,
  );
  final hasRemote = (data.kinds?.remote ?? 0) > 0;
  final aiRow = askAiRow(
    env,
    l10n.libraryMenuAskAiAlbum,
    AskAiTarget.album(data.key.encode(), album.title),
  );
  final editRow = MenuItemSpec(
    MenuItemId.edit,
    icon: KIcons.edit,
    title: l10n.libraryMenuEditAlbum,
    subtitle: data.canEdit
        ? l10n.librarySongCount(album.trackCount)
        : l10n.tagEditNothing,
    enabled: data.canEdit,
    action: MenuAction.run((ctx) async {
      final ids = await data.editIds?.call() ?? data.ids;
      if (!ctx.mounted) return;
      await openTagEditor(ctx, trackIds: ids, albumTitle: album.title);
    }),
  );
  final remove = removeRows(
    env,
    data.ids.length,
    kinds: data.kinds,
    ids: data.ids,
    groupName: album.title,
  );
  // Advanced: A3 Edit · A4 Remove / Delete (always last).
  final advanced = <List<MenuItemSpec>>[
    [editRow, if (aiRow.soon) aiRow],
    if (remove.isNotEmpty) remove,
  ];

  final playlistAction = MenuAction.addToPlaylist(
    AddToPlaylistRequest(
      tracks: data.ids,
      sourceLabel: l10n.playlistPickerFrom(album.title),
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

  // Root groups: 1 Context · 2 Save (only without bar) · 3 This item · 3b Go to + Copy · 4 Advanced.
  final contextGroup = playRows(l10n, data.ids, context, own: own);
  final saveGroup = <MenuItemSpec>[
    if (bar == null) ...[
      favoriteAllRow(
        l10n,
        enabled: data.ids.isNotEmpty,
        add: (c, _) => addTracksToFavorites(c, data.ids),
      ),
      addToPlaylistRow(l10n, data.ids, l10n.playlistPickerFrom(album.title)),
    ],
    ...data.keep,
  ];
  final itemGroup = <MenuItemSpec>[if (!aiRow.soon) aiRow];
  final goCopyGroup = <MenuItemSpec>[?goResult.row, ?copyResult.row];

  return MenuSpec(
    header: MenuHeader(
      image: MenuImage.album,
      title: album.title,
      subtitle: [
        if (artistName != null && artistName.isNotEmpty) artistName,
        if (album.year != null) '${album.year}',
      ].join(' • '),
      note: [
        l10n.librarySongCount(album.trackCount),
        formatTotalDuration(l10n, album.durationMs),
      ].join(' • '),
      itemKey: album.key,
      art: TrackArt.local(coverKey: album.coverKey, seed: album.key),
      action: MenuTrailingSpec(
        icon: KIcons.imageEdit,
        tooltip: l10n.coverEditAlbumTooltip,
        action: MenuAction.runOver(
          (ctx) => pickCustomCover(
            ctx,
            CustomCoverKind.album,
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
