import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../../library/ui/menus/online_song_entry.dart';
import '../../../media/domain/remote_sources.dart';
import '../../../plugins/state/remote_sources_provider.dart';
import '../../data/tracks/card_refs.dart';
import '../../state/online_data_providers.dart';
import '../../state/song_info/compose_song_links.dart';
import '../../state/song_info/song_info_inputs.dart';
import '../search/online_locations.dart';

/// The facts of one online song, rebuilt when any input changes: the state of
/// its source, the pages its plugin has, the ids stored for the song, and the
/// link rule inputs while the plugin is live. Runs no plugin and makes no
/// request.
///
/// Until the source state is known (the rows have not arrived) the texts stay
/// plain with no link: the state a page opened early must not guess.
final onlineSongFactsProvider = Provider.autoDispose
    .family<OnlineSongLinks, OnlineSongKey>((ref, song) {
      final remote = song.remote;
      final (known, state) = ref.watch(
        remoteSourcesProvider.select(
          (s) => (s != RemoteSources.unknown, s.stateOf(remote)),
        ),
      );
      if (!known) return OnlineSongLinks.plain(song);
      final (hasArtist, hasAlbum) = ref.watch(
        onlineCapabilitiesProvider(remote.installId)
            .select((c) => (c?.artist ?? false, c?.album ?? false)),
      );
      final refs = ref.watch(storedCardRefsProvider(song.id));
      return composeSongLinks(
        song: song,
        state: state,
        hasArtistPage: hasArtist,
        hasAlbumPage: hasAlbum,
        refs: refs.hasError ? CardRefs.empty : refs.value ?? CardRefs.empty,
        liveRule: state == TrackSourceState.removed
            ? null
            : ref.watch(liveLinkRuleProvider(remote.installId)),
        artistLocation: OnlineLocations.artist,
        albumLocation: OnlineLocations.album,
      );
    });

/// The app's [OnlineSongEntry]: the facts of [onlineSongFactsProvider].
class OnlineSongEntryImpl implements OnlineSongEntry {
  const OnlineSongEntryImpl();

  @override
  ProviderListenable<OnlineSongLinks> linksOf(OnlineSongKey song) =>
      onlineSongFactsProvider(song);
}
