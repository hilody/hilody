import 'package:hilody_ui/hilody_ui.dart';

import '../../../media/domain/library_keys.dart';
import '../../../media/domain/play_context.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/browse/browse_items.dart';
import '../../domain/ask_ai_target.dart';
import '../../domain/browse/menu_targets.dart';
import '../../domain/membership/library_membership.dart';
import '../browse/library_labels.dart';
import '../../state/custom_cover_providers.dart' show CustomCoverKind;
import '../covers/pick_custom_cover.dart';
import '../library_locations.dart';
import '../membership/exclude_flow.dart';
import 'favorite_all.dart';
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
}

/// Menu of an album. On the album's own page ([OwnOrigin]) there is no
/// "Go to album" and no Play / Shuffle (the page has the buttons).
MenuSpec buildAlbumMenu(AlbumMenuData data, MenuOrigin origin, MenuEnv env) {
  final l10n = env.l10n;
  final album = data.album;
  final own = origin is OwnOrigin;
  final pages = <String, MenuPageSpec>{};

  final MenuItemSpec artistRow;
  if (album.isVa) {
    artistRow = MenuItemSpec(
      MenuItemId.goArtist,
      icon: KIcons.artists,
      title: l10n.libraryMenuGoArtist,
      subtitle: l10n.libraryVariousArtists,
      enabled: false,
    );
  } else {
    final artistLink = linkRow(
      id: MenuItemId.goArtist,
      icon: KIcons.artists,
      manyIcon: KIcons.artistsMany,
      title: l10n.libraryMenuGoArtist,
      targets: [
        for (final o in data.owners)
          LinkTarget(o.name, LibraryLocations.artist(o.key)),
      ],
      manyText: l10n.libraryArtistCount(data.owners.length),
      noneText: l10n.libraryMenuNoArtist,
      pageKey: 'artists',
      pageTitle: l10n.libraryArtistsOf(album.title),
      targetIcon: KIcons.artists,
    );
    if (artistLink.page != null) pages['artists'] = artistLink.page!;
    artistRow = artistLink.item;
  }

  final artistName = album.isVa ? l10n.libraryVariousArtists : album.artist;

  final folderLink = folderLinks(
    env,
    data.folders,
    intro: l10n.libraryMenuFoldersIntroAlbum(data.folders.length),
    pageTitle: l10n.libraryMenuFoldersOf(album.title),
  );
  if (folderLink?.page != null) pages['folders'] = folderLink!.page!;

  final context = PlayContext(
    PlayContextKind.album,
    ref: album.key,
    label: album.title,
  );
  final hide =
      data.ids.isNotEmpty &&
          data.kinds != null &&
          data.kinds!.remote == 0 &&
          data.kinds!.local > 0
      ? MenuAction.run((ctx) => excludeAndSay(ctx, data.ids))
      : null;
  final advanced = [removeRows(env, data.ids.length, hide: hide)];
  return MenuSpec(
    header: MenuHeader(
      image: MenuImage.album,
      title: album.title,
      subtitle: [
        if (artistName != null && artistName.isNotEmpty) artistName,
        if (album.year != null) '${album.year}',
        l10n.librarySongCount(album.trackCount),
        formatTotalDuration(l10n, album.durationMs),
      ].join(' · '),
      itemKey: album.key,
      art: TrackArt.local(coverKey: album.coverKey, seed: album.key),
      action: MenuTrailingSpec(
        icon: KIcons.imageEdit,
        tooltip: l10n.coverEditAlbumTooltip,
        action: MenuAction.runOver(
          (ctx) =>
              pickCustomCover(ctx, CustomCoverKind.album, data.key.encode()),
        ),
      ),
    ),
    groups: withAdvanced(
      [
        [
          if (!own)
            MenuItemSpec(
              MenuItemId.goAlbum,
              icon: KIcons.album,
              title: l10n.libraryMenuGoAlbum,
              subtitle: album.title,
              action: MenuAction.go(LibraryLocations.album(data.key)),
            ),
          artistRow,
          ?folderLink?.item,
        ],
        [
          ...playRows(l10n, data.ids, context, own: own),
          addToPlaylistRow(
            l10n,
            data.ids,
            l10n.playlistPickerFrom(album.title),
          ),
          favoriteAllRow(
            l10n,
            enabled: data.ids.isNotEmpty,
            add: (c, _) => addTracksToFavorites(c, data.ids),
          ),
          soonRow(
            MenuItemId.edit,
            KIcons.edit,
            l10n.libraryMenuEditAlbum,
            subtitle: l10n.librarySongCount(album.trackCount),
          ),
          askAiRow(
            env,
            l10n.libraryMenuAskAiAlbum,
            AskAiTarget.album(data.key.encode(), album.title),
          ),
        ],
      ],
      advanced,
      l10n.libraryMenuAdvanced,
    ),
    advanced: advanced,
    pages: pages,
    queueIds: data.ids,
  );
}
