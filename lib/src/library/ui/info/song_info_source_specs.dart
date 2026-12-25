import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/remote_sources.dart';
import '../../../plugins/domain/plugin_page_location.dart';
import '../../domain/info/song_details.dart';
import '../../state/menus/online_song_entry.dart';
import 'song_info_formats.dart';
import 'song_info_row_helpers.dart';
import 'song_info_spec.dart';

/// What the info page knows about the source of an online song, right now:
/// the places its artists and album can open, the usable web link, and the
/// state and name of its plugin. The default knows nothing (plain texts, no
/// link, an available source of no known name): a local song and the count of
/// empty fields use it.
class SongInfoOnline {
  const SongInfoOnline({
    this.links = const OnlineSongLinks(),
    this.state = TrackSourceState.available,
    this.sourceName,
    this.returnsOnReinstall = false,
    this.known = true,
  });

  final OnlineSongLinks links;
  final TrackSourceState state;

  /// The plugin's name (a removed plugin keeps its last one); null when no
  /// row says it.
  final String? sourceName;

  /// A reinstall brings a removed plugin's songs back.
  final bool returnsOnReinstall;

  /// The sources have answered. Before that nothing is said about the plugin
  /// (no row, no name, no state): a guess would show "Unknown" for a moment.
  final bool known;

  bool get removed => state == TrackSourceState.removed;
}

/// The Artist row of an online song: the stored text with the artists that
/// have a page of the plugin linked and the text between them plain; with no
/// page at all it is one plain text that can be copied.
InfoRowSpec onlineArtistsRow(
  AppLocalizations l10n,
  SongDetails d,
  OnlineSongLinks links,
) {
  final pieces = links.artists;
  if (!pieces.any((p) => p.place != null)) {
    return textRow(InfoRowId.artists, l10n.libraryInfoArtist, d.artistText);
  }
  return InfoRowSpec(
    InfoRowId.artists,
    l10n.libraryInfoArtist,
    kind: InfoRowKind.pieces,
    pieces: [
      for (final p in pieces)
        InfoPiece(
          p.text,
          link: p.place == null
              ? null
              : InfoLink(
                  p.text,
                  p.place!.location,
                  l10n.libraryInfoGoArtist(p.text),
                  extra: p.place!.name,
                ),
        ),
    ],
  );
}

/// The Album row of an online song: a link to the plugin's page, never to the
/// library album page; plain text that can be copied without a page.
InfoRowSpec onlineAlbumRow(
  AppLocalizations l10n,
  SongDetails d,
  OnlineSongLinks links,
) {
  final place = links.album?.place;
  final name = infoText(links.album?.name ?? d.album);
  if (place == null || name == null) {
    return textRow(InfoRowId.album, l10n.libraryInfoAlbum, d.album);
  }
  return linksRow(InfoRowId.album, l10n.libraryInfoAlbum, [
    InfoLink(
      name,
      place.location,
      l10n.libraryInfoGoAlbum(name),
      extra: place.name,
    ),
  ]);
}

/// Rows of the Source group (it takes the place of the File group): the
/// plugin, the web link when there is a usable one, the song's id on the
/// plugin and the day it was added.
List<InfoRowSpec> sourceRows(
  AppLocalizations l10n,
  SongDetails d,
  SongInfoOnline online,
) {
  final remote = d.remote!;
  final name = infoText(online.sourceName);
  final web = online.links.webLink;
  return [
    if (online.known)
      InfoRowSpec(
        InfoRowId.plugin,
        l10n.libraryInfoSourcePlugin,
        kind: InfoRowKind.source,
        value: name,
        installId: remote.installId,
        gone: online.removed,
        links: online.removed || name == null
            ? const []
            : [
                InfoLink(
                  name,
                  pluginPageLocation(remote.installId),
                  l10n.libraryInfoGoPlugin(name),
                ),
              ],
      ),
    if (web != null)
      InfoRowSpec(
        InfoRowId.webLink,
        l10n.libraryInfoSourceLink,
        kind: InfoRowKind.webLink,
        value: web,
        openLabel: name == null
            ? l10n.onlineOpenLink
            : l10n.libraryInfoOpenOn(name),
      ),
    textRow(InfoRowId.locator, l10n.libraryInfoSourceCode, remote.locator),
    textRow(
      InfoRowId.added,
      l10n.libraryInfoAdded,
      formatInfoDate(d.addedAt, l10n.localeName),
    ),
  ];
}
