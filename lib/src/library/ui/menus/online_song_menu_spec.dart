import 'package:flutter/widgets.dart' show BuildContext;
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/remote_sources.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_info.dart';
import '../../domain/browse/menu_targets.dart';
import '../membership/remove_from_library_flow.dart';
import 'link_rows.dart' show linkPageFrom, songAlbumRow, songArtistRow;
import 'menu_items.dart';
import 'menu_model.dart';
import 'menu_origin.dart';
import 'online_song_entry.dart';
import 'song_menu_header.dart';
import 'web_link_rows.dart';

/// What the menu of an online song knows about its source, read before it
/// opens.
class OnlineMenuFacts {
  const OnlineMenuFacts({
    required this.state,
    required this.sourceName,
    required this.copyLink,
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

  /// Copy / open the web link; the link is the argument.
  final Future<void> Function(BuildContext context, String url) copyLink;
  final Future<void> Function(BuildContext context, String url) openLink;

  /// Play next / Add to queue only for a song that can play.
  bool get queueable => state == TrackSourceState.available;
}

/// The menu of an online song outside the Online tab: the library's song menu
/// without file rows, in four groups:
///
/// 1. Go to album · Go to artist (Library pages when [inLibrary]; plugin pages
///    when not in Library for a plugin row; omitted for a non-plugin cloud row
///    outside the Library)
/// 2. Lyrics source
/// 3. Add to playlist… · Favourite · Add / Remove from library · Select
/// 4. Copy link · Open on the source (plugin rows only; disabled when the
///    plugin was removed and a link is still known)
MenuSpec buildOnlineSongMenuSpec({
  required TrackInfo info,
  required TrackLinks trackLinks,
  required bool favorite,
  required bool selected,
  required OnlineMenuFacts? facts,
  required MenuOrigin origin,
  required MenuEnv env,
  bool inLibrary = false,
  String? lyricsLabel,
  Future<void> Function(BuildContext context)? openLyrics,
}) {
  final l10n = env.l10n;
  final id = info.id;
  final isCloudOnly = info.remote == null && info.cloudSourceUid != null;
  final pluginFacts = isCloudOnly ? null : facts;
  final links = pluginFacts?.links;
  final sourceName = pluginFacts?.sourceName ?? trackLinks.sourceName;

  final goToGroups = <List<MenuItemSpec>>[
    if (inLibrary)
      [
        ?songAlbumRow(trackLinks, origin, env, showWhenMissing: false),
        songArtistRow(trackLinks.artists, l10n),
      ]
    else if (links != null)
      ..._pageGroups(env, links),
  ];

  final libraryRow = inLibrary
      ? MenuItemSpec(
          MenuItemId.library,
          icon: KIcons.removeFromLibrary,
          title: l10n.libraryMenuRemoveFromLibrary,
          action: MenuAction.run(
            (ctx) =>
                removeFromLibraryAndSay(ctx, [id], singleTitle: info.title),
          ),
        )
      : MenuItemSpec(
          MenuItemId.library,
          icon: KIcons.addToLibrary,
          title: l10n.libraryMenuAddToLibrary,
          action: MenuAction.run((ctx) => addToLibraryAndSay(ctx, [id])),
        );

  final linkRows = _webLinkGroup(
    l10n,
    info: info,
    facts: pluginFacts,
    links: links,
    sourceName: sourceName,
  );

  final groups = <List<MenuItemSpec>>[
    ...goToGroups,
    [lyricsSourceRow(l10n, lyricsLabel, openLyrics)],
    [
      addToPlaylistRow(
        l10n,
        [id],
        info.title,
        excludePlaylistUid: origin is PlaylistOrigin ? origin.uid : null,
      ),
      MenuItemSpec(
        MenuItemId.favorite,
        icon: favorite ? KIcons.heartFilled : KIcons.heart,
        title: favorite ? l10n.libraryFavoriteRemove : l10n.libraryFavoriteAdd,
        action: MenuAction.favorite([id], on: !favorite),
      ),
      libraryRow,
      MenuItemSpec(
        MenuItemId.select,
        icon: selected ? KIcons.deselect : KIcons.select,
        title: selected ? l10n.libraryMenuDeselect : l10n.libraryMenuSelect,
        action: MenuAction.select(id, on: !selected),
      ),
    ],
    if (linkRows.isNotEmpty) linkRows,
  ];
  return MenuSpec(
    header: songMenuHeader(
      l10n,
      title: info.title,
      art: TrackArt.of(info),
      artist: trackLinks.artists.isEmpty
          ? info.artist
          : trackLinks.artists.map((a) => a.name).join(', '),
      album: info.album,
      remote: true,
      sourceName: sourceName,
      duration: info.durationMs == null
          ? null
          : Duration(milliseconds: info.durationMs!),
      pluginGone: pluginFacts?.state == TrackSourceState.removed,
    ),
    groups: [
      for (final g in groups)
        if (g.isNotEmpty) g,
    ],
    // A song that cannot play has no footer: the queue would skip it.
    queueIds: pluginFacts == null || pluginFacts.queueable ? [id] : const [],
    origin: origin,
    // Close the menu when tapping ♥ can change Library membership: adding ♥
    // to a song outside the Library (trigger adds it) or un-favoriting an
    // online song (confirmation may remove it). Adding ♥ to a song already in
    // the Library keeps the menu open with its live ♥ row.
    favoriteClosesMenu: !inLibrary || favorite,
  );
}

List<MenuItemSpec> _webLinkGroup(
  AppLocalizations l10n, {
  required TrackInfo info,
  required OnlineMenuFacts? facts,
  required OnlineSongLinks? links,
  required String? sourceName,
}) {
  if (facts == null || sourceName == null) return const [];
  final removed = facts.state == TrackSourceState.removed;
  if (removed) {
    final storedUrl = info.remote?.webUrl;
    final knownLink =
        links?.webLink ??
        (storedUrl != null && storedUrl.isNotEmpty ? storedUrl : null);
    if (knownLink == null) return const [];
    return [
      for (final row in webLinkRows(
        l10n,
        sourceName: sourceName,
        copy: (_) async {},
        open: (_) async {},
      ))
        MenuItemSpec(row.id, icon: row.icon, title: row.title, enabled: false),
    ];
  }
  final url = links?.webLink;
  if (url == null) return const [];
  return webLinkRows(
    l10n,
    sourceName: sourceName,
    copy: (ctx) => facts.copyLink(ctx, url),
    open: (ctx) => facts.openLink(ctx, url),
  );
}

/// "Go to album" and "Go to artist" of the pages the plugin can open: one row
/// per kind, the group is empty when there is none.
List<List<MenuItemSpec>> _pageGroups(MenuEnv env, OnlineSongLinks links) {
  final l10n = env.l10n;
  // One place per artist page, the first name that links to it.
  final artists = <OnlinePlace>[];
  for (final piece in links.artists) {
    final place = piece.place;
    if (place != null && !artists.any((p) => p.location == place.location)) {
      artists.add(place);
    }
  }
  final album = links.album?.place;
  return [
    [
      if (album != null)
        MenuItemSpec(
          MenuItemId.goAlbum,
          icon: KIcons.album,
          title: l10n.onlineGoToAlbum(album.name),
          action: MenuAction.go(album.location, extra: album.name),
        ),
      if (artists.length == 1)
        MenuItemSpec(
          MenuItemId.goArtist,
          icon: KIcons.artists,
          title: l10n.onlineGoToArtist(artists.single.name),
          action: MenuAction.go(
            artists.single.location,
            extra: artists.single.name,
          ),
        )
      else if (artists.length > 1)
        MenuItemSpec(
          MenuItemId.goArtist,
          icon: KIcons.artistsMany,
          title: l10n.libraryMenuGoArtist,
          subtitle: l10n.libraryArtistCount(artists.length),
          chips: [
            for (final p in artists)
              MenuChipSpec(p.name, MenuAction.go(p.location, extra: p.name)),
          ],
          chipsOpen: artists.length < linkPageFrom,
        ),
    ],
  ];
}
