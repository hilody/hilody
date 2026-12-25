import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../library/state/menus/online_song_entry.dart';
import '../../../media/domain/track_id.dart';
import '../../../playback/state/track_info_providers.dart';

/// The pages the artist and album lines of Now Playing may open for the song
/// [id]: the plugin's pages of an online song, kept up to date while watched
/// (the source can be removed or locked, the stored ids can arrive late).
///
/// Null for a local song and while its facts have not been read. Keyed by the
/// song, so an answer for the previous song never reaches the next one: the
/// screen watches the provider of the song it shows.
final nowPlayingSongLinksProvider = Provider.autoDispose
    .family<OnlineSongLinks?, TrackId>((ref, id) {
      final info = ref.watch(trackInfoProvider(id)).value;
      final remote = info?.remote;
      if (info == null || remote == null) return null;
      return ref.watch(
        onlineSongLinksProvider(
          OnlineSongKey(
            id: id,
            remote: remote,
            artistText: info.artist,
            albumName: info.album,
          ),
        ),
      );
    });
