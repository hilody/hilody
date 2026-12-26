import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:hilody_ui/hilody_ui.dart';

import '../../../media/domain/cloud_account_states.dart';
import '../../../media/domain/remote_sources.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_info.dart';
import '../../../playback/ui/track_block.dart';
import '../../domain/browse/menu_targets.dart';
import '../../domain/playlists/playlist_models.dart';
import '../library_locations.dart';
import '../membership/remove_from_library_flow.dart';
import 'copy_menu.dart';
import 'go_to_menu.dart';
import 'keep_rows.dart';
import 'link_rows.dart';
import 'menu_items.dart';
import 'menu_model.dart';
import 'menu_origin.dart';
import '../../state/menus/online_song_entry.dart';
import 'song_menu_header.dart';
import 'web_link_rows.dart';

/// What the menu of an online song knows about its source, read before it
/// opens.
class OnlineMenuFacts {
  const OnlineMenuFacts({
    required this.state,
    required this.sourceName,
    required this.openLink,
    this.links,
  });

  /// Whether the source can play the song now.
  final TrackSourceState state;

  /// The plugin's name, kept when the plugin is removed.
  final String? sourceName;

  /// The pages and web link of the song; null when the port is missing, failed
  /// or took too long (the linked rows are then left out).
  final OnlineSongLinks? links;

  /// Open the web link; the link is the argument.
  final Future<void> Function(BuildContext context, String url) openLink;

  /// Play next / Add to queue only for a song that can play.
  bool get queueable => state == TrackSourceState.available;
}

/// The menu of an online or cloud song accessed through [TrackInfo] (R), in
/// the fixed group order:
///
/// - Group 2 (Save): ♥ · Add to playlist (when no bar), Add to library (when
///   not yet in library)
/// - Group 3 (This item): Lyrics source, Select (when no bar)
/// - Group 3b (Go to + Copy): consolidated Go to (library destinations when
///   [inLibrary], plugin pages when outside library) + Copy (cloud copies only
///   title / artist / album; plugin uses `links.webLink` when fetched before
///   opening, falls back to stored `remote.webUrl`, and omits Link when neither
///   exists).
/// - Group 4 (Advanced ›): A1 Source ("Open on <source>" for plugins),
///   A3 Edit song info (dimmed outside the library), A4 Remove ("Remove from library" when [inLibrary])
/// - Action bar (5 slots) when [useActionBar].
MenuSpec buildOnlineSongMenuSpec({
  required TrackInfo info,
  required TrackLinks trackLinks,
  required bool favorite,
  required bool selected,
  required OnlineMenuFacts? facts,
  CloudAccountState? cloud,
  required MenuOrigin origin,
  required MenuEnv env,
  bool inLibrary = false,
  String? lyricsLabel,
  ValueListenable<String>? liveLyricsLabel,
  Future<bool> Function(BuildContext context)? openLyrics,
  bool useActionBar = true,
  List<MenuItemSpec> keep = const [],
}) {
  final l10n = env.l10n;
  final id = info.id;
  final isCloudOnly = isCloudTrack(info);
  final pluginFacts = isCloudOnly ? null : facts;
  final links = pluginFacts?.links;
  final cloudState = isCloudOnly
      ? effectiveCloudState(info, trackLinks, cloud)
      : null;
  final sourceName = isCloudOnly
      ? (cloudState?.name ?? trackLinks.sourceName)
      : (pluginFacts?.sourceName ?? trackLinks.sourceName);
  final removed = pluginFacts?.state == TrackSourceState.removed;
  final playable = pluginFacts == null || pluginFacts.queueable;
  final hasBar = useActionBar;
  final trimmedSource = sourceName?.trim();
  final nonEmptySource = trimmedSource == null || trimmedSource.isEmpty
      ? null
      : trimmedSource;
  final headerBlock = isCloudOnly
      ? (cloudState == null ? null : cloudTrackBlock(l10n, cloudState))
      : (pluginFacts == null
            ? null
            : trackBlockOf(l10n, info, (
                state: pluginFacts.state,
                name: nonEmptySource,
              )));
  final unavailableReason = playable
      ? null
      : (headerBlock?.message ?? l10n.libraryRowCannotPlay);

  // Destinations for "Đi tới".
  final goDestinations = <GoDestination>[];
  if (inLibrary) {
    final albumDest = albumGoDestination(
      l10n,
      links: trackLinks,
      info: info,
      origin: origin,
    );
    if (albumDest != null) goDestinations.add(albumDest);
    if (trackLinks.artists.isEmpty) {
      goDestinations.add(
        GoDestination.missing(
          kind: GoDestKind.artist,
          reason: l10n.libraryMenuNoArtist,
        ),
      );
    } else {
      for (final a in trackLinks.artists) {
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
    for (final a in trackLinks.albumArtists) {
      if (origin is ArtistOrigin && origin.key == a.key) continue;
      goDestinations.add(
        GoDestination(
          kind: GoDestKind.albumArtist,
          name: a.name,
          action: MenuAction.go(LibraryLocations.artist(a.key)),
        ),
      );
    }
  } else if (links != null) {
    final album = links.album?.place;
    if (album != null) {
      goDestinations.add(
        GoDestination(
          kind: GoDestKind.album,
          name: album.name,
          action: MenuAction.go(album.location, extra: album.name),
        ),
      );
    }
    final seen = <String>{};
    for (final piece in links.artists) {
      final place = piece.place;
      if (place != null && seen.add(place.location)) {
        goDestinations.add(
          GoDestination(
            kind: GoDestKind.artist,
            name: place.name,
            action: MenuAction.go(place.location, extra: place.name),
          ),
        );
      }
    }
  }

  final goResult = buildGoToRow(l10n, goDestinations);

  final artistText = trackLinks.artists.isEmpty
      ? info.artist
      : trackLinks.artists.map((a) => a.name).join(', ');
  // Copy fields: cloud songs have only title / artist / album (no "Artist –
  // Title", path, or link). Plugin songs use links?.webLink if online facts
  // loaded before opening, fall back to stored info.remote?.webUrl, and omit
  // Link when neither exists.
  final liveUrl = links?.webLink?.trim();
  final storedUrl = info.remote?.webUrl?.trim();
  final copyLinkUrl = isCloudOnly
      ? null
      : (liveUrl != null && liveUrl.isNotEmpty)
      ? liveUrl
      : (storedUrl != null && storedUrl.isNotEmpty)
      ? storedUrl
      : null;
  final copyResult = buildCopyRow(
    l10n,
    songCopyFields(
      title: info.title,
      artist: artistText,
      album: info.album,
      webLink: copyLinkUrl,
      sourceName: sourceName,
      includeArtistTitle: !isCloudOnly,
    ),
  );

  final pages = <String, MenuPageSpec>{
    if (goResult.page != null) goToPageKey: goResult.page!,
    if (copyResult.page != null) copyPageKey: copyResult.page!,
  };

  final lyricsRow = lyricsSourceRow(
    l10n,
    lyricsLabel,
    openLyrics,
    liveLabel: liveLyricsLabel,
  );

  // Advanced › A1 Source (Open on <source> for plugin songs).
  final openOnRow = _openOnRow(
    env,
    info: info,
    facts: pluginFacts,
    links: links,
    sourceName: sourceName,
  );
  // Advanced › A4 Remove ("Remove from library" when already in library).
  final removeFromLibraryRow = inLibrary
      ? MenuItemSpec(
          MenuItemId.library,
          icon: KIcons.removeFromLibrary,
          title: l10n.libraryMenuRemoveFromLibrary,
          action: MenuAction.run(
            (ctx) =>
                removeFromLibraryAndSay(ctx, [id], singleTitle: info.title),
          ),
        )
      : null;

  final advanced = <List<MenuItemSpec>>[
    if (openOnRow != null) [openOnRow],
    [editSongRow(l10n, info, inLibrary: inLibrary)],
    if (lyricsRow.soon) [lyricsRow],
    if (removeFromLibraryRow != null) [removeFromLibraryRow],
  ];

  final playlistAction = MenuAction.addToPlaylist(
    AddToPlaylistRequest(
      tracks: [id],
      sourceLabel: info.title,
      excludePlaylistUid: origin is PlaylistOrigin ? origin.uid : null,
    ),
  );
  final selectAction = MenuAction.select(id, on: !selected);

  // Root groups: 2 Save · 3 This item · 3b Go to + Copy · 4 Advanced.
  final saveGroup = <MenuItemSpec>[
    if (!hasBar) ...[
      MenuItemSpec(
        MenuItemId.favorite,
        icon: favorite ? KIcons.heartFilled : KIcons.heart,
        title: favorite ? l10n.libraryFavoriteRemove : l10n.libraryFavoriteAdd,
        action: MenuAction.favorite([id], on: !favorite),
      ),
      addToPlaylistRow(
        l10n,
        [id],
        info.title,
        excludePlaylistUid: origin is PlaylistOrigin ? origin.uid : null,
      ),
    ],
    if (!inLibrary)
      MenuItemSpec(
        MenuItemId.library,
        icon: KIcons.addToLibrary,
        title: l10n.libraryMenuAddToLibrary,
        action: MenuAction.run((ctx) => addToLibraryAndSay(ctx, [id])),
      ),
    ...keep,
  ];
  final itemGroup = <MenuItemSpec>[
    if (!lyricsRow.soon) lyricsRow,
    if (!hasBar)
      MenuItemSpec(
        MenuItemId.select,
        icon: selected ? KIcons.deselect : KIcons.select,
        title: selected ? l10n.libraryMenuDeselect : l10n.libraryMenuSelect,
        action: selectAction,
      ),
  ];
  final goCopyGroup = <MenuItemSpec>[?goResult.row, ?copyResult.row];

  return MenuSpec(
    header: songMenuHeader(
      l10n,
      title: info.title,
      art: TrackArt.of(info),
      artist: artistText,
      remote: true,
      sourceName: sourceName,
      duration: info.durationMs == null
          ? null
          : Duration(milliseconds: info.durationMs!),
      pluginGone: headerBlock == null && removed,
      block: headerBlock,
    ),
    groups: withAdvanced(
      [saveGroup, itemGroup, goCopyGroup],
      advanced,
      l10n.libraryMenuAdvanced,
    ),
    advanced: advanced,
    pages: pages,
    // A song that cannot play has no queue footer: the queue would skip it.
    queueIds: playable ? [id] : const [],
    actionBar: hasBar
        ? MenuActionBarSpec(
            kind: MenuBarKind.song,
            queueIds: [id],
            playNextDisabledReason: unavailableReason,
            enqueueDisabledReason: unavailableReason,
            favoriteIds: [id],
            favoriteOn: favorite,
            playlistAction: playlistAction,
            selectAction: selectAction,
            selected: selected,
          )
        : null,
    origin: origin,
    // Un-favoriting an online song closes the menu to show the confirmation
    // dialog; adding ♥ on a song outside the library also closes because the
    // DB trigger adds it to the library. Adding ♥ on an in-library song updates
    // in place without closing.
    favoriteClosesWhenOn: true,
    favoriteClosesWhenOff: !inLibrary,
  );
}

MenuItemSpec? _openOnRow(
  MenuEnv env, {
  required TrackInfo info,
  required OnlineMenuFacts? facts,
  required OnlineSongLinks? links,
  required String? sourceName,
}) {
  if (facts == null || sourceName == null) return null;
  final l10n = env.l10n;
  final removed = facts.state == TrackSourceState.removed;
  if (removed) {
    final storedUrl = info.remote?.webUrl;
    final knownLink =
        links?.webLink ??
        (storedUrl != null && storedUrl.isNotEmpty ? storedUrl : null);
    if (knownLink == null) return null;
    return openOnSourceRow(
      l10n,
      sourceName: sourceName,
      open: null,
      enabled: false,
      subtitle: l10n.libraryMenuPluginGone(sourceName),
    );
  }
  final url = links?.webLink;
  if (url == null) return null;
  return openOnSourceRow(
    l10n,
    sourceName: sourceName,
    open: (ctx) => facts.openLink(ctx, url),
  );
}
