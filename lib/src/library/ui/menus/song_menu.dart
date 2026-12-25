import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/cloud_account_states.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_info.dart';
import '../../../playback/ui/track_block.dart';
import '../../domain/ask_ai_target.dart';
import '../../domain/browse/menu_targets.dart';
import '../../domain/playlists/playlist_models.dart';
import '../library_locations.dart';
import '../membership/exclude_flow.dart';
import 'copy_menu.dart';
import 'go_to_menu.dart';
import 'link_rows.dart';
import 'menu_items.dart';
import 'menu_model.dart';
import 'menu_origin.dart';
import 'online_song_menu_spec.dart';
import 'song_menu_header.dart';

/// Everything the menu of one song shows, loaded before it opens.
class SongMenuData {
  const SongMenuData({
    required this.info,
    required this.links,
    required this.favorite,
    required this.selected,
    this.inLibrary = false,
    this.lyricsLabel,
    this.liveLyricsLabel,
    this.openLyrics,
    this.online,
    this.cloud,
    this.keep = const [],
  });

  final TrackInfo info;
  final TrackLinks links;

  final bool favorite;
  final bool selected;

  /// Whether an online (`remote`) song is currently in the Library; always
  /// false for local songs.
  final bool inLibrary;

  /// Subtitle of the "Lyrics source" row; null when not known.
  final String? lyricsLabel;

  /// Live subtitle for "Lyrics source" while the menu remains open.
  final ValueListenable<String>? liveLyricsLabel;

  /// Opens the lyrics modal of the song over the open menu; null without a
  /// lyrics module (the row is then a soon row inside Advanced). Returns true
  /// when the menu underneath should close too.
  final Future<bool> Function(BuildContext context)? openLyrics;

  /// What the source of an online song says (state, pages, web link); null
  /// for a local song and before the app supplied it.
  final OnlineMenuFacts? online;

  /// Cloud account state of a cloud track (available, gone, needsLogin,
  /// offline, unreachable, removed); null for local and plugin songs.
  final CloudAccountState? cloud;

  /// Rows of the extension for this song, in the save group.
  final List<MenuItemSpec> keep;
}

/// Menu of a song in the fixed group order.
///
/// [origin] filters out destinations pointing back to the current page (own
/// album, own artist, own folder). When [useActionBar] is true (library,
/// playlist, history), Favorite / Add to playlist / Select live in the sticky
/// 5-slot action bar; when false (Queue, Now Playing), they stay in the body.
MenuSpec buildSongMenu(
  SongMenuData data,
  MenuOrigin origin,
  MenuEnv env, {
  bool useActionBar = true,
}) {
  final l10n = env.l10n;
  final info = data.info;
  final links = data.links;
  final id = info.id;
  if (info.status == TrackAvailability.remote) {
    return buildOnlineSongMenuSpec(
      info: info,
      trackLinks: links,
      favorite: data.favorite,
      selected: data.selected,
      inLibrary: data.inLibrary,
      facts: data.online,
      cloud: data.cloud,
      origin: origin,
      env: env,
      lyricsLabel: data.lyricsLabel,
      liveLyricsLabel: data.liveLyricsLabel,
      openLyrics: data.openLyrics,
      useActionBar: useActionBar,
      keep: data.keep,
    );
  }

  final goDestinations = <GoDestination>[];
  final albumDest = albumGoDestination(
    l10n,
    links: links,
    info: info,
    origin: origin,
    includeMissing: true,
  );
  if (albumDest != null) goDestinations.add(albumDest);

  if (links.artists.isEmpty) {
    goDestinations.add(
      GoDestination.missing(
        kind: GoDestKind.artist,
        reason: l10n.libraryMenuNoArtist,
      ),
    );
  } else {
    for (final a in links.artists) {
      if (origin is ArtistOrigin && origin.key == a.key) continue;
      goDestinations.add(
        GoDestination(
          kind: GoDestKind.artist,
          name: a.name,
          action: MenuAction.go(LibraryLocations.artist(a.key)),
        ),
      );
    }
  }

  for (final a in links.albumArtists) {
    if (origin is ArtistOrigin && origin.key == a.key) continue;
    goDestinations.add(
      GoDestination(
        kind: GoDestKind.albumArtist,
        name: a.name,
        action: MenuAction.go(LibraryLocations.artist(a.key)),
      ),
    );
  }

  final folder = links.folder;
  final ownFolder =
      folder != null &&
      origin is FolderOrigin &&
      origin.sourceId == folder.sourceId &&
      origin.folderKey == folder.folderKey;
  if (folder != null && !ownFolder) {
    goDestinations.add(folderDestination(env, folder));
  }

  final goResult = buildGoToRow(l10n, goDestinations);
  final artistText = links.artists.isEmpty
      ? info.artist
      : links.artists.map((a) => a.name).join(', ');
  final copyResult = buildCopyRow(
    l10n,
    songCopyFields(
      title: info.title,
      artist: artistText,
      album: info.album,
      filePath: links.filePath,
    ),
  );

  final pages = <String, MenuPageSpec>{
    if (goResult.page != null) goToPageKey: goResult.page!,
    if (copyResult.page != null) copyPageKey: copyResult.page!,
  };

  final lyricsRow = lyricsSourceRow(
    l10n,
    data.lyricsLabel,
    data.openLyrics,
    liveLabel: data.liveLyricsLabel,
  );
  final aiRow = askAiRow(
    env,
    l10n.libraryMenuAskAiSong,
    AskAiTarget.song(
      AskAiTrack(
        id: id.value,
        title: info.title,
        artist: info.artists.isEmpty
            ? info.artist ?? ''
            : info.artists.join(', '),
        album: info.album,
      ),
    ),
  );

  final playlistAction = MenuAction.addToPlaylist(
    AddToPlaylistRequest(
      tracks: [id],
      sourceLabel: info.title,
      excludePlaylistUid: origin is PlaylistOrigin ? origin.uid : null,
    ),
  );
  final selectAction = MenuAction.select(id, on: !data.selected);

  // Advanced: A1 Source · A3 Edit · A4 Remove / Delete (always last).
  final advanced = <List<MenuItemSpec>>[
    if (ownFolder) [revealRow(env, links.filePath ?? env.pathOf(folder))],
    [
      editSongRow(l10n, info, inLibrary: links.inLibrary),
      if (lyricsRow.soon) lyricsRow,
      if (aiRow.soon) aiRow,
    ],
    removeRows(
      env,
      1,
      hide: MenuAction.run(
        (ctx) => excludeAndSay(ctx, [id], singleTitle: info.title),
      ),
    ),
  ];

  // Root groups: 2 Save · 3 This item · 3b Go to + Copy · 4 Advanced.
  final saveGroup = <MenuItemSpec>[
    if (!useActionBar) ...[
      MenuItemSpec(
        MenuItemId.favorite,
        icon: data.favorite ? KIcons.heartFilled : KIcons.heart,
        title: data.favorite
            ? l10n.libraryFavoriteRemove
            : l10n.libraryFavoriteAdd,
        action: MenuAction.favorite([id], on: !data.favorite),
      ),
      addToPlaylistRow(
        l10n,
        [id],
        info.title,
        excludePlaylistUid: origin is PlaylistOrigin ? origin.uid : null,
      ),
    ],
    ...data.keep,
  ];
  final itemGroup = <MenuItemSpec>[
    if (!lyricsRow.soon) lyricsRow,
    if (!useActionBar)
      MenuItemSpec(
        MenuItemId.select,
        icon: data.selected ? KIcons.deselect : KIcons.select,
        title: data.selected
            ? l10n.libraryMenuDeselect
            : l10n.libraryMenuSelect,
        action: selectAction,
      ),
    if (!aiRow.soon) aiRow,
  ];
  final goCopyGroup = <MenuItemSpec>[?goResult.row, ?copyResult.row];

  final isCloud = info.cloudSourceUid != null;
  final cloudState = isCloud
      ? effectiveCloudState(info, links, data.cloud)
      : null;
  final block = cloudState == null ? null : cloudTrackBlock(l10n, cloudState);
  final sourceName = isCloud ? (cloudState?.name ?? links.sourceName) : null;

  return MenuSpec(
    header: songMenuHeader(
      l10n,
      title: info.title,
      art: TrackArt.of(info),
      artist: artistText,
      remote: isCloud,
      sourceName: sourceName,
      duration: info.durationMs == null
          ? null
          : Duration(milliseconds: info.durationMs!),
      block: block,
    ),
    groups: withAdvanced(
      [saveGroup, itemGroup, goCopyGroup],
      advanced,
      l10n.libraryMenuAdvanced,
    ),
    advanced: advanced,
    pages: pages,
    queueIds: [id],
    actionBar: useActionBar
        ? MenuActionBarSpec(
            kind: MenuBarKind.song,
            queueIds: [id],
            favoriteIds: [id],
            favoriteOn: data.favorite,
            playlistAction: playlistAction,
            selectAction: selectAction,
            selected: data.selected,
          )
        : null,
    origin: origin,
  );
}

bool _isTailRemoval(MenuItemSpec item) =>
    item.id == MenuItemId.playlistRemove ||
    item.id == MenuItemId.removeFromQueue ||
    item.id == MenuItemId.delete;

/// Adapts a song [MenuSpec] for contextual hosts (Playlist entry, Queue row,
/// Now Playing, History, Most played) while preserving the fixed group
/// order:
///
/// 1. Context ([leadingGroup] + non-removal rows of [playlistGroup])
/// 2. Save (♥ · Add to playlist when [queueButtons] is false; Add to library)
/// 3. This item (Lyrics · Select when [queueButtons] is false · Ask AI)
/// 3b. Go to + Copy
/// 4. Advanced ›
/// 5. Remove from here ([tailGroup] + removal rows of [playlistGroup])
MenuSpec withSongPageRows(
  MenuSpec spec, {
  required AppLocalizations l10n,
  List<MenuItemSpec> playlistGroup = const [],
  bool favoriteRow = true,
  bool selectRow = true,
  bool queueButtons = true,
  bool askRow = true,
  List<MenuItemSpec> leadingGroup = const [],
  MenuItemSpec? selectReplacement,
  List<MenuItemSpec> tailGroup = const [],
}) {
  if (playlistGroup.isEmpty &&
      favoriteRow &&
      selectRow &&
      queueButtons &&
      askRow &&
      leadingGroup.isEmpty &&
      selectReplacement == null &&
      tailGroup.isEmpty) {
    return spec;
  }

  final contextRows = <MenuItemSpec>[
    ...leadingGroup,
    for (final item in playlistGroup)
      if (!_isTailRemoval(item)) item,
  ];
  final removeRowsTail = <MenuItemSpec>[
    for (final item in playlistGroup)
      if (_isTailRemoval(item)) item,
    ...tailGroup,
  ];

  final bar = spec.actionBar;
  final keepBar = queueButtons && bar != null;

  // Classify existing root items into their canonical group buckets so adding or
  // promoting rows never scrambles group order.
  final saveRows = <MenuItemSpec>[];
  final itemRows = <MenuItemSpec>[];
  final goCopyRows = <MenuItemSpec>[];
  final advancedRows = <MenuItemSpec>[];

  for (final group in spec.groups) {
    for (final item in group) {
      switch (item.id) {
        case MenuItemId.favorite:
          if (favoriteRow) saveRows.add(item);
        case MenuItemId.playlist ||
            MenuItemId.library ||
            MenuItemId.keepOffline:
          saveRows.add(item);
        case MenuItemId.lyrics:
          itemRows.add(item);
        case MenuItemId.ai:
          if (askRow) itemRows.add(item);
        case MenuItemId.select:
          if (selectRow) itemRows.add(selectReplacement ?? item);
        case MenuItemId.goTo ||
            MenuItemId.goAlbum ||
            MenuItemId.goArtist ||
            MenuItemId.goAlbumArtist ||
            MenuItemId.goFolder ||
            MenuItemId.goGenre ||
            MenuItemId.goLanguage ||
            MenuItemId.copy:
          goCopyRows.add(item);
        case MenuItemId.advanced:
          advancedRows.add(item);
        default:
          itemRows.add(item);
      }
    }
  }

  // When a caller turns off the action bar on a spec built with one (e.g.
  // Queue or Now Playing), restore ♥ / Playlist / Select into Groups 2 & 3.
  if (!keepBar && bar != null) {
    final promotedSave = <MenuItemSpec>[
      if (favoriteRow &&
          bar.favoriteIds.isNotEmpty &&
          !saveRows.any((r) => r.id == MenuItemId.favorite))
        MenuItemSpec(
          MenuItemId.favorite,
          icon: bar.favoriteOn ? KIcons.heartFilled : KIcons.heart,
          title: bar.favoriteOn
              ? l10n.libraryFavoriteRemove
              : l10n.libraryFavoriteAdd,
          action: MenuAction.favorite(bar.favoriteIds, on: !bar.favoriteOn),
        ),
      if (bar.playlistAction != null &&
          !saveRows.any((r) => r.id == MenuItemId.playlist))
        MenuItemSpec(
          MenuItemId.playlist,
          icon: KIcons.playlistAdd,
          title: l10n.libraryMenuAddToPlaylist,
          action: bar.playlistAction,
        ),
    ];
    saveRows.insertAll(0, promotedSave);

    if (selectRow && !itemRows.any((r) => r.id == MenuItemId.select)) {
      final promotedSelect =
          selectReplacement ??
          (bar.selectAction == null
              ? null
              : MenuItemSpec(
                  MenuItemId.select,
                  icon: bar.selected ? KIcons.deselect : KIcons.select,
                  title: bar.selected
                      ? l10n.libraryMenuDeselect
                      : l10n.libraryMenuSelect,
                  action: bar.selectAction,
                ));
      if (promotedSelect != null) {
        final aiIndex = itemRows.indexWhere((r) => r.id == MenuItemId.ai);
        if (aiIndex < 0) {
          itemRows.add(promotedSelect);
        } else {
          itemRows.insert(aiIndex, promotedSelect);
        }
      }
    }
  }

  // When keeping the action bar, still honour favoriteRow / selectRow / selectReplacement.
  MenuActionBarSpec? updatedBar = bar;
  if (keepBar) {
    if (!favoriteRow) {
      updatedBar = updatedBar!.copyWith(
        favoriteDisabledReason: l10n.libraryMenuBarAlreadyFavorites,
      );
    }
    if (!selectRow) {
      updatedBar = updatedBar!.copyWith(
        selectAction: null,
        selectDisabledReason: l10n.libraryMenuBarNoSelect,
      );
    } else if (selectReplacement != null && selectReplacement.action != null) {
      updatedBar = updatedBar!.copyWith(
        selectAction: selectReplacement.action,
        selected: selectReplacement.selected ?? updatedBar.selected,
      );
    }
  }

  final groups = <List<MenuItemSpec>>[
    if (contextRows.isNotEmpty) contextRows,
    if (saveRows.isNotEmpty) saveRows,
    if (itemRows.isNotEmpty) itemRows,
    if (goCopyRows.isNotEmpty) goCopyRows,
    if (advancedRows.isNotEmpty) advancedRows,
    if (removeRowsTail.isNotEmpty) removeRowsTail,
  ];

  return spec.copyWith(
    groups: groups,
    queueIds: queueButtons ? null : const [],
    actionBar: keepBar ? updatedBar : null,
    clearActionBar: !keepBar,
  );
}
