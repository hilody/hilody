import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/online/playing_source_fetch.dart';
import '../../domain/online/playing_source_row.dart';
import '../track_lyrics_providers.dart';
import 'lyrics_sources_provider.dart';
import 'online_commands_provider.dart';
import 'online_lookup_providers.dart';
import 'playing_source_provider.dart';

/// The tapped fetch of the track's own source's lyrics; lives as long as the
/// app, so closing the modal does not cancel a run.
final playingSourceFetchProvider = Provider<PlayingSourceFetch>((ref) {
  final fetch = PlayingSourceFetch(
    client: ref.watch(lyricsRunClientProvider),
    cache: ref.watch(onlineCacheStoreProvider),
    commands: ref.watch(onlineLyricsCommandsProvider),
    runs: ref.watch(playingSourceRunsProvider),
    sourceOf: (track) {
      final own = ref.read(playingSourceProvider(track));
      if (own == null) return null;
      return sourcesForTrack(
        ref.read(lyricsSourceListProvider),
        own,
      ).where((s) => s.item != null).firstOrNull;
    },
    loaded: () => ref.read(playingTrackIdProvider),
    // A real subscription: a provider nobody watches is paused, and a paused
    // listener would miss the change.
    listenLoaded: (onChange) {
      final sub = ref.container.listen(
        playingTrackIdProvider,
        (_, next) => onChange(next),
      );
      return sub.close;
    },
    onStored: (track) {
      final f = ref.read(lyricsFactsProvider(track)).value;
      if (f == null) return;
      final target = lookupTargetOf(f, ref.read(playingSourceProvider(track)));
      ref.read(onlineLookupsProvider).recheck(target.jobKey);
    },
  );
  ref.onDispose(fetch.dispose);
  return fetch;
});
