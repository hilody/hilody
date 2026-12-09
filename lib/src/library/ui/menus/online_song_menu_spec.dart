import 'package:flutter/widgets.dart' show BuildContext;
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../../media/domain/remote_sources.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_info.dart';
import '../../domain/browse/menu_targets.dart';
import 'link_rows.dart' show linkPageFrom;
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
/// without file rows, with the groups of the song's source.
///
/// 1. Favourite · Add to playlist · Select
/// 2. Lyrics source
/// 3. Go to artist · Go to album (the plugin's pages)
/// 4. Copy link · Open on the source
///
/// Group 3 holds only pages that can be opened (source available, an id
/// stored, the plugin has the page); group 4 only a link that may be shown
/// (it stays for a removed plugin). Both are left out when the facts are
/// missing.
MenuSpec buildOnlineSongMenuSpec({
  required TrackInfo info,
  required TrackLinks trackLinks,
  required bool favorite,
  required bool selected,
  required OnlineMenuFacts? facts,
  required MenuOrigin origin,
  required MenuEnv env,
  String? lyricsLabel,
  Future<void> Function(BuildContext context)? openLyrics,
}) {
  final l10n = env.l10n;
  final id = info.id;
  final links = facts?.links;
  final sourceName = facts?.sourceName ?? trackLinks.sourceName;
  final groups = <List<MenuItemSpec>>[
    [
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
      MenuItemSpec(
        MenuItemId.select,
        icon: selected ? KIcons.deselect : KIcons.select,
        title: selected ? l10n.libraryMenuDeselect : l10n.libraryMenuSelect,
        action: MenuAction.select(id, on: !selected),
      ),
    ],
    [lyricsSourceRow(l10n, lyricsLabel, openLyrics)],
    if (links != null) ..._pageGroups(env, links),
    if (facts != null && links?.webLink != null && sourceName != null)
      webLinkRows(
        l10n,
        sourceName: sourceName,
        copy: (ctx) => facts.copyLink(ctx, links!.webLink!),
        open: (ctx) => facts.openLink(ctx, links!.webLink!),
      ),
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
      pluginGone: facts?.state == TrackSourceState.removed,
    ),
    groups: [
      for (final g in groups)
        if (g.isNotEmpty) g,
    ],
    // A song that cannot play has no footer: the queue would skip it.
    queueIds: facts == null || facts.queueable ? [id] : const [],
    origin: origin,
  );
}

/// "Go to artist" and "Go to album" of the pages the plugin can open: one row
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
      if (album != null)
        MenuItemSpec(
          MenuItemId.goAlbum,
          icon: KIcons.album,
          title: l10n.onlineGoToAlbum(album.name),
          action: MenuAction.go(album.location, extra: album.name),
        ),
    ],
  ];
}
