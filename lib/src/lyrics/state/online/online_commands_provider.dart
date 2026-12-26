import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/state/database_providers.dart';
import '../../data/online/online_lyrics_commands.dart';
import '../../domain/lyrics_status.dart';
import '../../domain/online/lookup_target.dart';
import '../lyrics_choice_commands.dart';
import '../track_lyrics_providers.dart';
import 'playing_source_provider.dart';
import 'online_lookup_providers.dart';
import 'word_times_refresh_provider.dart';

/// Keep, reject and choose online lyrics. Reads what a track shows at the
/// moment of the call, so the provider of that track must be watched (the
/// modal watches it).
final onlineLyricsCommandsProvider = Provider<OnlineLyricsCommands>(
  (ref) => OnlineLyricsCommands(
    db: ref.watch(appDatabaseProvider),
    pins: ref.watch(pinStoreProvider),
    cache: ref.watch(onlineCacheStoreProvider),
    rejects: ref.watch(rejectStoreProvider),
    now: ref.watch(lyricsClockProvider),
    run: ref.watch(lyricsParseRunnerProvider),
    shownOnline: (track) => switch (ref.read(trackLyricsProvider(track))) {
      LyricsShown(:final lyrics) => lyrics.online,
      LyricsInstrumental(:final ref) => ref,
      _ => null,
    },
    cacheKeyOf: (track, providerId) {
      final f = ref.read(lyricsFactsProvider(track)).value;
      if (f == null) return null;
      final item = f.item;
      if (item != null && item.installId == providerId) return item.cacheKey;
      return LookupTarget(trackId: track, query: f.query).cacheKey;
    },
    playingOf: (track) {
      final own = ref.read(playingSourceProvider(track));
      final item = own?.item;
      return own == null || item == null ? null : (item: item, name: own.name);
    },
    onRejected: (track) {
      // The own source keeps its row, so no delete tells the quiet search.
      ref.read(wordTimesRefreshProvider).forget();
      final f = ref.read(lyricsFactsProvider(track)).value;
      if (f == null) return;
      final target = lookupTargetOf(f, ref.read(playingSourceProvider(track)));
      ref.read(onlineLookupsProvider).recheck(target.jobKey);
    },
  ),
);
