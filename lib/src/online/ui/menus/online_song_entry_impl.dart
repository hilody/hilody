import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

// reuse-ok: ui-no-data: appDatabaseProvider, for the card ref queries
import '../../../database/state/database_providers.dart';
import '../../../library/state/menus/online_song_entry.dart';
import '../../../media/domain/remote_sources.dart';
import '../../../plugins/state/plugin_store_providers.dart'
    show installedPluginsProvider;
import '../../../plugins/state/remote_sources_provider.dart';
// reuse-ok: ui-no-data: type CardRefs, for CardRefs.empty
import '../../data/tracks/card_refs.dart';
import '../../domain/contract/online_capabilities.dart';
// reuse-ok: ui-no-data: queries watchCardRefs, watchEditedArtists
import '../../data/tracks/card_refs_watch.dart';
import '../../state/actions/online_copy_link.dart' show linkRuleInputsProvider;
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
      final edited = ref.watch(editedArtistsProvider(song.id));
      return composeSongLinks(
        edited: edited.value,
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

  @override
  Future<OnlineSongLinks> readLinks(
    ProviderContainer container,
    OnlineSongKey song,
  ) async {
    final remote = song.remote;
    final sources = container.read(remoteSourcesProvider);
    // The same state as the watched facts: nothing is linked before the rows
    // have arrived.
    if (sources == RemoteSources.unknown) return OnlineSongLinks.plain(song);
    final state = sources.stateOf(remote);
    // The plugin list is a stream: outside the online tab nobody has read it
    // yet, and the capabilities of a plugin not yet listed would be empty.
    final plugins = container.listen(installedPluginsProvider, (_, _) {});
    final OnlineCapabilities? capabilities;
    try {
      await container.read(installedPluginsProvider.future);
      capabilities = container.read(
        onlineCapabilitiesProvider(remote.installId),
      );
    } finally {
      plugins.close();
    }
    final refs = await watchCardRefs(
      container.read(appDatabaseProvider),
      song.id,
    ).first;
    final edited = await watchEditedArtists(
      container.read(appDatabaseProvider),
      song.id,
    ).first;
    final rule = state == TrackSourceState.removed
        ? null
        : await container.read(linkRuleInputsProvider).read(remote.installId);
    return composeSongLinks(
      song: song,
      state: state,
      hasArtistPage: capabilities?.artist ?? false,
      hasAlbumPage: capabilities?.album ?? false,
      refs: refs,
      edited: edited,
      liveRule: rule,
      artistLocation: OnlineLocations.artist,
      albumLocation: OnlineLocations.album,
    );
  }
}
