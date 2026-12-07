import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../media/domain/track_id.dart';
import '../../domain/online/playing_source_info.dart';
import '../../domain/online/playing_source_row.dart';
import '../track_lyrics_providers.dart';
import 'lyrics_sources_provider.dart';
import 'online_lookup_providers.dart';
import 'playing_source_provider.dart';
import '../lyrics_choice_commands.dart' show lyricsClockProvider;
import '../../../plugins/state/plugin_store_providers.dart';

/// The row "Nguồn đang phát" of a track: null when the track has no own
/// source with lyrics, when the track cannot play (its lyrics are unavailable)
/// or while the source list is not loaded. Watching it starts no lookup
/// beyond what [trackLyricsProvider] does for the modal.
final playingSourceInfoProvider = Provider.autoDispose
    .family<PlayingSourceInfo?, TrackId>((ref, id) {
      final own = ref.watch(playingSourceProvider(id));
      final item = own?.item;
      if (own == null || item == null) return null;
      if (ref.watch(localLyricsReadProvider(id)).value?.unavailable != null) {
        return null;
      }
      final known = !ref
          .watch(pluginConfigStatusProvider(item.installId))
          .isLoading;
      if (!known || !ref.watch(lyricsSourcesLoadedProvider)) return null;
      final source = sourcesForTrack(
        ref.watch(lyricsSourceListProvider),
        own,
      ).where((s) => s.item != null).firstOrNull;
      if (source == null) return null;
      final cache = ref.watch(onlineCacheEntriesProvider(item.cacheKey));
      final pin = ref.watch(lyricsPinProvider(id));
      final duration = ref.watch(
        lyricsFactsProvider(id).select((f) => f.value?.duration),
      );
      final run = ref.watch(
        playingRunsProvider.select((m) => m[item.cacheKey]),
      );
      return playingSourceInfo(
        source: source,
        run: run,
        cache: cache.value ?? const [],
        pin: pin.value,
        shown: ref.watch(trackLyricsProvider(id)),
        now: DateTime.fromMillisecondsSinceEpoch(
          ref.read(lyricsClockProvider)(),
        ),
        duration: duration,
      );
    });
