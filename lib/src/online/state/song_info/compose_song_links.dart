import '../../../library/ui/menus/online_song_entry.dart';
import '../../../media/domain/remote_sources.dart';
import '../../../plugins/domain/package/host_rules.dart' show publicHostProblem;
import '../../data/lookup/link_rule_inputs.dart';
import '../../data/tracks/card_refs.dart';
import '../../domain/tracks/artist_spans.dart';
import '../../domain/tracks/cover_rule.dart';

/// The facts of one online song from what the app knows right now. Pure: every
/// input is a value, so each can change on its own and the answer follows.
///
/// - [state]: whether the source can play the song; pages open only while it
///   is [TrackSourceState.available].
/// - [hasArtistPage], [hasAlbumPage]: the plugin has that page.
/// - [refs]: the ids stored for the song.
/// - [liveRule]: the link rule inputs of the song's plugin while it is live
///   (same install, same account); null when they are not known (yet).
/// - [artistLocation], [albumLocation]: the router location of a page of the
///   install (first) with the plugin's id (second).
OnlineSongLinks composeSongLinks({
  required OnlineSongKey song,
  required TrackSourceState state,
  required bool hasArtistPage,
  required bool hasAlbumPage,
  required CardRefs refs,
  required LinkRule? liveRule,
  required String Function(String installId, String id) artistLocation,
  required String Function(String installId, String id) albumLocation,
}) {
  final installId = song.remote.installId;
  final open = state == TrackSourceState.available;
  final text = song.artistText ?? '';
  final album = song.albumName;
  final albumRef = refs.album;
  final spans = open && hasArtistPage && refs.artists.isNotEmpty
      ? splitArtistText(text, [for (final a in refs.artists) a.name])
      : splitArtistText(text, const []);
  return OnlineSongLinks(
    artists: [
      for (final s in spans)
        OnlineTextPiece(
          s.text,
          place: s.ref == null
              ? null
              : OnlinePlace(
                  location: artistLocation(installId, refs.artists[s.ref!].id),
                  name: s.text,
                ),
        ),
    ],
    album: album == null || album.isEmpty
        ? null
        : OnlineAlbum(
            album,
            place: open && hasAlbumPage && albumRef != null
                ? OnlinePlace(
                    location: albumLocation(installId, albumRef.id),
                    name: album,
                  )
                : null,
          ),
    webLink: songWebLink(
      song.remote.webUrl,
      live: state != TrackSourceState.removed,
      liveRule: liveRule,
    ),
  );
}

/// The stored web [url] when it may be shown, else null; always under the
/// link rule.
///
/// [live] (the source is the same install and not removed): the plugin's
/// hosts and settings through [liveRule]; without them (not read yet, not
/// readable) there is no link. Not live: the link already passed the full rule
/// when it was stored, so it is checked once more with its own host as the
/// only allowed host and no settings, never the hosts of another package that
/// now has the install id. Never throws.
String? songWebLink(
  String? url, {
  required bool live,
  required LinkRule? liveRule,
}) {
  if (url == null) return null;
  try {
    if (live) {
      if (liveRule == null) return null;
      return persistableCoverUrl(
        url,
        manifestHosts: liveRule.manifestHosts,
        configValues: liveRule.configValues,
      );
    }
    final host = Uri.tryParse(url)?.host ?? '';
    // Its own host must be a public name, as the hosts of a manifest are.
    if (publicHostProblem(host) != null) return null;
    return persistableCoverUrl(
      url,
      manifestHosts: {host},
      configValues: const [],
    );
  } on Object {
    return null;
  }
}
