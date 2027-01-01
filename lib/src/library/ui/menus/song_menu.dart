import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart' show BuildContext;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/cloud_account_states.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_info.dart';
import '../../../playback/ui/track_block.dart';
import '../../domain/ask_ai_target.dart';
import '../../domain/browse/menu_targets.dart';
import '../../domain/playlists/playlist_models.dart';
import '../../state/menus/other_source_entry.dart';
import '../library_locations.dart';
import '../membership/exclude_flow.dart';
import 'copy_menu.dart';
import 'go_to_menu.dart';
import 'keep_rows.dart';
import 'link_rows.dart';
import 'menu_items.dart';
import 'menu_layout.dart';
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
    this.otherSource,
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
  /// lyrics module (the row is then omitted). Returns true
  /// when the menu underneath should close too.
  final Future<bool> Function(BuildContext context)? openLyrics;

  /// What the source of an online song says (state, pages, web link); null
  /// for a local song and before the app supplied it.
  final OnlineMenuFacts? online;

  /// Cloud account state of a cloud track (available, gone, needsLogin,
  /// offline, unreachable, removed); null for local and plugin songs.
  final CloudAccountState? cloud;

  /// Offline actions supplied by the extension for this song.
  final List<MenuItemSpec> keep;

  /// Set when the song may be listened to somewhere else.
  final OtherSourceOffer? otherSource;
}

/// [origin] filters out links back to the current album, artist or folder.
MenuSpec buildSongMenu(SongMenuData data, MenuOrigin origin, MenuEnv env) {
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
      keep: data.keep,
      otherSource: data.otherSource,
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
  final isCloud = isCloudTrack(info);
  final cloudState = isCloud
      ? effectiveCloudState(info, links, data.cloud)
      : null;
  final block = cloudState == null ? null : cloudTrackBlock(l10n, cloudState);
  final sourceName = isCloud ? (cloudState?.name ?? links.sourceName) : null;

  return placeMenu(
    MenuSpec(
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
      groups: [
        [
          ...data.keep,
          lyricsRow,
          songSelectRow(l10n, id, data.selected),
          ?aiRow,
          ?goResult.row,
          ?copyResult.row,
          if (links.inLibrary || info.status == TrackAvailability.missing)
            editSongRow(l10n, info),
          if (ownFolder) revealRow(env, links.filePath ?? env.pathOf(folder)),
          ...removeRows(
            env,
            1,
            hide: MenuAction.run(
              (ctx) => excludeAndSay(ctx, [id], singleTitle: info.title),
            ),
          ),
        ],
      ],
      pages: pages,
      actionBar: MenuActionBarSpec(
        kind: MenuBarKind.song,
        queueIds: [id],
        playNextDisabledReason: block?.queueDisabledReason,
        enqueueDisabledReason: block?.queueDisabledReason,
        favoriteIds: [id],
        favoriteOn: data.favorite,
        playlistAction: playlistAction,
      ),
      origin: origin,
    ),
    isCloud ? MenuKind.cloudSong : MenuKind.song,
  );
}

/// Re-place both levels together so host actions participate in the same
/// five-row limit, even if the original menu already had an Advanced page.
MenuSpec withSongPageRows(
  MenuSpec spec, {
  required AppLocalizations l10n,
  List<MenuItemSpec> playlistGroup = const [],
  bool favoriteRow = true,
  bool selectRow = true,
  MenuKind? kind,
  bool askRow = true,
  List<MenuItemSpec> leadingGroup = const [],
  MenuItemSpec? selectReplacement,
  List<MenuItemSpec> tailGroup = const [],
}) {
  final extras = [...leadingGroup, ...playlistGroup, ...tailGroup];
  if (extras.isEmpty &&
      favoriteRow &&
      selectRow &&
      askRow &&
      selectReplacement == null &&
      kind == null) {
    return spec;
  }
  final ids = extras.map((r) => r.id).toSet();
  final original = [
    for (final row in [
      ...spec.groups.expand((g) => g),
      ...spec.advanced.expand((g) => g),
    ])
      // "Change version…" already is the way elsewhere: never two rows.
      if (row.id != MenuItemId.otherSource || !ids.contains(MenuItemId.version))
        row,
  ];
  kind ??= switch (ids) {
    _ when ids.contains(MenuItemId.playlistRemove) => MenuKind.playlistSong,
    _ when ids.contains(MenuItemId.historyRemove) => MenuKind.historySong,
    _ when ids.contains(MenuItemId.songHistory) => MenuKind.mostPlayedSong,
    _ when original.any((r) => r.id == MenuItemId.keepOffline) =>
      MenuKind.cloudSong,
    _ => MenuKind.song,
  };
  return placeMenu(
    spec.copyWith(
      groups: [
        [
          ...extras,
          for (final row in original)
            if (row.id == MenuItemId.select) ...[
              if (selectRow) selectReplacement ?? row,
            ] else if (askRow || row.id != MenuItemId.ai)
              row,
        ],
      ],
      advanced: const [],
      actionBar: favoriteRow
          ? spec.actionBar
          : spec.actionBar?.copyWith(
              favoriteDisabledReason: l10n.libraryMenuBarAlreadyFavorites,
            ),
    ),
    kind,
  );
}
