import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/library_locations.dart';
import '../../../library/ui/menus/navigate_after.dart';
import '../../../library/state/menus/online_song_entry.dart';
import '../../../media/domain/library_keys.dart';
import '../../../media/domain/track_id.dart';
import '../../../media/domain/track_info.dart';
import '../state/now_playing_song_links.dart';

/// Artist names of [info] in tag order (the single [TrackInfo.artist] when the
/// track has no split list).
List<String> trackArtistNames(TrackInfo info) => [
  if (info.artists.isNotEmpty)
    ...info.artists
  else if (info.artist != null && info.artist!.trim().isNotEmpty)
    info.artist!,
];

bool canGoToAlbum(TrackInfo? info) => info?.albumKey != null;

bool canGoToArtist(TrackInfo? info) =>
    info != null && trackArtistNames(info).isNotEmpty;

/// Opens the track's album page. [beforeNavigate] runs first: the host closes
/// what covers the page (a sheet).
void goToAlbum(
  BuildContext context,
  TrackInfo info, {
  VoidCallback? beforeNavigate,
}) {
  final key = info.albumKey;
  if (key == null) return;
  final router = GoRouter.of(context);
  navigateAfter(beforeNavigate, () => router.go(LibraryLocations.album(key)));
}

/// Opens the artist page; with several artists asks which one first.
Future<void> goToArtist(
  BuildContext context,
  TrackInfo info, {
  VoidCallback? beforeNavigate,
}) async {
  final names = trackArtistNames(info);
  if (names.isEmpty) return;
  final router = GoRouter.of(context);
  var name = names.first;
  if (names.length > 1) {
    final l10n = AppLocalizations.of(context);
    final chosen = await showSelectionPicker<String>(
      context,
      title: Text(l10n.playbackPickArtist),
      selected: null,
      options: [
        for (final n in names) SelectionOption(value: n, title: Text(n)),
      ],
    );
    if (chosen == null || !context.mounted) return;
    name = chosen;
  }
  navigateAfter(
    beforeNavigate,
    () => router.go(LibraryLocations.artist(ArtistKey(groupKey(name)))),
  );
}

/// The artist pages of an online song the plugin can open, one per page, in
/// the order the names are written. A name without a page is not among them.
List<OnlinePlace> onlineArtistPlaces(OnlineSongLinks? links) {
  final places = <OnlinePlace>[];
  for (final piece in links?.artists ?? const <OnlineTextPiece>[]) {
    final place = piece.place;
    if (place != null && !places.any((p) => p.location == place.location)) {
      places.add(place);
    }
  }
  return places;
}

/// The album page of an online song, null when it cannot be opened.
OnlinePlace? onlineAlbumPlace(OnlineSongLinks? links) => links?.album?.place;

/// Opens the plugin's page of [place] on top of the current one, with its name
/// as the page's hint. [beforeNavigate] runs first.
void goToOnlinePlace(
  BuildContext context,
  OnlinePlace place, {
  VoidCallback? beforeNavigate,
}) {
  final router = GoRouter.of(context);
  navigateAfter(
    beforeNavigate,
    () => router.push<void>(place.location, extra: place.name),
  );
}

/// Opens an artist page of an online song; with several pages asks which one
/// first (the names of artists without a page are not offered).
Future<void> goToOnlineArtist(
  BuildContext context,
  List<OnlinePlace> places, {
  VoidCallback? beforeNavigate,
}) async {
  if (places.isEmpty) return;
  var place = places.first;
  if (places.length > 1) {
    final l10n = AppLocalizations.of(context);
    final chosen = await showSelectionPicker<OnlinePlace>(
      context,
      title: Text(l10n.playbackPickArtist),
      selected: null,
      options: [
        for (final p in places) SelectionOption(value: p, title: Text(p.name)),
      ],
    );
    if (chosen == null || !context.mounted) return;
    place = chosen;
  }
  goToOnlinePlace(context, place, beforeNavigate: beforeNavigate);
}

/// What a tap on the artist line of [info] does, null for plain text. A local
/// song opens its library artist page. An online song opens the plugin's
/// page of the artist, and only when the plugin has one (watched, so the line
/// follows the source going away or the ids arriving); never a library page
/// that happens to carry the same name.
Future<void> Function()? artistLineTap(
  BuildContext context,
  WidgetRef ref,
  TrackId id,
  TrackInfo info, {
  VoidCallback? beforeNavigate,
}) {
  if (info.status != TrackAvailability.remote) {
    return () => goToArtist(context, info, beforeNavigate: beforeNavigate);
  }
  final places = onlineArtistPlaces(ref.watch(nowPlayingSongLinksProvider(id)));
  if (places.isEmpty) return null;
  return () =>
      goToOnlineArtist(context, places, beforeNavigate: beforeNavigate);
}

/// What a tap on the album line of [info] does, null for plain text: the
/// library page of a local song, the plugin's page of an online one.
VoidCallback? albumLineTap(
  BuildContext context,
  WidgetRef ref,
  TrackId id,
  TrackInfo info, {
  VoidCallback? beforeNavigate,
}) {
  if (info.status != TrackAvailability.remote) {
    return canGoToAlbum(info)
        ? () => goToAlbum(context, info, beforeNavigate: beforeNavigate)
        : null;
  }
  final place = onlineAlbumPlace(ref.watch(nowPlayingSongLinksProvider(id)));
  if (place == null) return null;
  return () => goToOnlinePlace(context, place, beforeNavigate: beforeNavigate);
}
