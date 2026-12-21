import 'package:hilody_ui/hilody_ui.dart';

import '../../../media/domain/library_keys.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/browse/browse_items.dart';
import '../../domain/browse/menu_targets.dart';
import '../../domain/playlists/playlist_models.dart';
import '../browse/group_play.dart';
import '../browse/library_labels.dart';
import '../library_locations.dart';
import 'copy_menu.dart';
import 'favorite_all.dart';
import 'go_to_menu.dart';
import 'link_rows.dart';
import 'menu_items.dart';
import 'menu_model.dart';
import 'menu_origin.dart';

/// Which kind of group a [GroupMenuData] is.
enum GroupMenuKind { genre, language }

/// Everything the menu of a genre or a language shows, loaded before it
/// opens. [key] is the `track_genres.genre_key`, or the language code (null =
/// the group without a language).
class GroupMenuData {
  const GroupMenuData({
    required this.kind,
    required this.key,
    required this.name,
    required this.ids,
    required this.albums,
    required this.folders,
    required this.durationMs,
  });

  final GroupMenuKind kind;
  final String? key;

  /// Display name (the genre as written, the language's name).
  final String name;
  final List<TrackId> ids;
  final List<AlbumSummary> albums;
  final List<FolderRef> folders;
  final int durationMs;
}

/// Menu of a genre or a language in the fixed group order.
///
/// Coming-soon rows (split genres / language detection) sit inside Advanced so
/// root stays free of coming-soon rows.
MenuSpec buildGroupMenu(GroupMenuData data, MenuOrigin origin, MenuEnv env) {
  final l10n = env.l10n;
  final genre = data.kind == GroupMenuKind.genre;
  final own = origin is OwnOrigin;

  final albumDestinations = <GoDestination>[
    for (final a in data.albums)
      if (AlbumKey.decode(a.key) case final key?)
        GoDestination(
          kind: GoDestKind.album,
          name: a.title,
          action: MenuAction.go(LibraryLocations.album(key)),
          cover: MenuCover(a.key, a.coverKey),
        ),
  ];

  final goDestinations = <GoDestination>[
    if (!own)
      GoDestination(
        kind: genre ? GoDestKind.genre : GoDestKind.language,
        name: data.name,
        action: MenuAction.go(
          genre
              ? LibraryLocations.genre(data.key!)
              : LibraryLocations.language(data.key),
        ),
      ),
    ...albumDestinations,
    for (final f in data.folders) folderDestination(env, f),
  ];
  final goResult = buildGoToRow(l10n, goDestinations);
  final copyResult = buildCopyRow(l10n, [
    CopyField(
      kind: genre ? CopyFieldKind.genreName : CopyFieldKind.languageName,
      value: data.name,
    ),
  ]);
  final pages = <String, MenuPageSpec>{
    if (goResult.page != null) goToPageKey: goResult.page!,
    if (copyResult.page != null) copyPageKey: copyResult.page!,
  };

  final context = genre
      ? genrePlayContext(data.key!, data.name)
      : languagePlayContext(data.key, data.name);
  // A Various Artists album names no artist: then the count is unknown, and
  // the line leaves it out.
  final artists = {for (final a in data.albums) a.artist ?? ''};
  final subtitle = genre
      ? data.albums.isEmpty
            ? l10n.libraryMenuNoAlbum
            : [
                if (!artists.contains(''))
                  l10n.libraryArtistCount(artists.length),
                l10n.libraryAlbumCount(albumDestinations.length),
              ].join(' · ')
      : (data.key == null ? l10n.libraryLanguageNoTag : '');
  final note = [
    l10n.librarySongCount(data.ids.length),
    formatTotalDuration(l10n, data.durationMs),
  ].join(' • ');

  // Coming-soon settings / split rows live in Advanced (never on root).
  final advanced = <List<MenuItemSpec>>[
    [
      if (genre)
        soonRow(
          MenuItemId.split,
          KIcons.genres,
          l10n.libraryMenuSplitGenres,
          subtitle: l10n.libraryMenuSplitGenresNote,
        )
      else
        soonRow(
          MenuItemId.languageSettings,
          KIcons.settings,
          l10n.libraryMenuLanguageDetection,
          subtitle: l10n.libraryMenuLanguageDetectionNote,
        ),
    ],
  ];

  final playlistAction = MenuAction.addToPlaylist(
    AddToPlaylistRequest(
      tracks: data.ids,
      sourceLabel: l10n.playlistPickerFrom(data.name),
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
          addToPlaylistRow(l10n, data.ids, l10n.playlistPickerFrom(data.name)),
        ];
  final goCopyGroup = <MenuItemSpec>[?goResult.row, ?copyResult.row];

  return MenuSpec(
    header: MenuHeader(
      image: MenuImage.tile,
      title: data.name,
      subtitle: subtitle,
      note: note,
      art: TrackArt.local(coverKey: null, seed: data.name),
      tileIcon: genre
          ? KIcons.genres
          : (data.key == null ? KIcons.help : KIcons.languages),
    ),
    groups: withAdvanced(
      [contextGroup, saveGroup, goCopyGroup],
      advanced,
      l10n.libraryMenuAdvanced,
    ),
    advanced: advanced,
    pages: pages,
    queueIds: data.ids,
    actionBar: bar,
  );
}
