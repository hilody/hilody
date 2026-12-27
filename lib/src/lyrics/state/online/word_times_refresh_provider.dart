import 'package:collection/collection.dart';
import 'package:drift/drift.dart' show TableUpdateQuery, UpdateKind;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/state/database_providers.dart';
import '../../../library/state/scan/read_rules_settings.dart';
import '../../../media/domain/track_id.dart';
import '../../../platform/domain/network_cost.dart';
import '../../../platform/state/network_cost_provider.dart';
import '../../../playback/state/playback_providers.dart';
import '../../../playback/state/player_ready.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../data/online/word_times_refresh.dart';
import '../../domain/lyrics_status.dart';
import '../../domain/online/lookup_target.dart';
import '../../domain/online/online_cache_pick.dart';
import '../../domain/online/online_lyrics_ref.dart';
import '../../domain/online/online_resolution.dart';
import '../../domain/online/online_rows.dart';
import '../lyrics_choice_commands.dart';
import '../lyrics_settings.dart';
import 'lyrics_sources_provider.dart';
import 'online_lookup_providers.dart';

/// The queue entry the player has loaded; null before the player exists.
final playingEntryIdProvider = Provider<int?>((ref) {
  if (!ref.watch(playerCreatedProvider)) return null;
  return ref.watch(nowPlayingProvider.select((n) => n.value?.entryId));
});

/// The quiet search for word times; lives as long as the app.
final wordTimesRefreshProvider = Provider<WordTimesRefresh>((ref) {
  final ms = ref.read(lyricsClockProvider);
  final refresh = WordTimesRefresh(
    client: () => ref.read(lyricsRunClientProvider),
    cache: ref.watch(onlineCacheStoreProvider),
    backoff: ref.watch(onlineBackoffProvider),
    plugins: () => [
      for (final s in ref.read(lyricsSourcesProvider))
        if (s.askable &&
            (ref
                    .read(pluginConfigStatusProvider(s.id))
                    .value
                    ?.manifest
                    ?.lyrics
                    ?.wordTimed ??
                false))
          s.id,
    ],
    offline: () =>
        ref.read(networkCostProvider).current == NetworkCostLevel.offline,
    artistRules: () => ref.read(currentReadRulesProvider).artistSplit,
    timer: ref.watch(lookupTimerProvider),
    now: () => DateTime.fromMillisecondsSinceEpoch(ms()),
    parse: ref.watch(lyricsParseRunnerProvider),
    entryOf: () => ref.read(playingEntryIdProvider),
    // A real subscription: a provider nobody watches is paused, and a paused
    // listener would miss the change.
    listenEntry: (onChange) {
      final sub = ref.container.listen(
        playingEntryIdProvider,
        (_, next) => onChange(next),
      );
      return sub.close;
    },
  );
  ref.onDispose(refresh.dispose);
  // Off means no title is sent from now on. On the container: the pass runs
  // with no view open, and a paused listener would miss the change.
  final auto = ref.container.listen(lyricsAutoSearchProvider, (_, on) {
    if (!on) refresh.forget();
  });
  ref.onDispose(auto.close);
  // "Xoá lời đã lưu" or a reject. The service's own writes are inserts.
  final db = ref.watch(appDatabaseProvider);
  final deletes = db
      .tableUpdates(
        TableUpdateQuery.onTable(
          db.onlineLyrics,
          limitUpdateKind: UpdateKind.delete,
        ),
      )
      .listen((_) => refresh.forget());
  ref.onDispose(deletes.cancel);
  return refresh;
});

/// Watched while the lyrics of a playing track are resolved. `onDispose`, not
/// `onCancel`: a covered view only pauses, and its lyrics block is still there.
final wordTimesViewProvider = Provider.autoDispose.family<void, TrackId>((
  ref,
  id,
) {
  ref.onDispose(ref.watch(wordTimesRefreshProvider).viewed(id));
});

/// Asks for word times when the playing track [id] shows line-timed lyrics the
/// automatic lookup saved earlier. [cache] holds the rows of the track.
void wantWordTimes(
  Ref ref,
  TrackId id, {
  required LookupTarget? target,
  required LyricsResolution resolution,
  required List<OnlineCacheEntry> cache,
  required bool autoOn,
  required bool started,
  required RejectedResults rejected,
}) {
  // Before every condition: the service must know when the entry was loaded,
  // and who looks.
  ref.watch(wordTimesViewProvider(id));
  if (!started || !autoOn || resolution.needsLookup) return;
  if (target == null || !target.searchable || target.query.duration == null) {
    return;
  }
  final state = resolution.state;
  if (state is! LyricsShown) return;
  final lyrics = state.lyrics;
  final online = lyrics.online;
  if (online == null || online.how != OnlineHow.auto || !lyrics.synced) return;
  if (lyrics.lines.any((line) => line.words.isNotEmpty)) return;
  final row = cache.firstWhereOrNull(
    (e) =>
        e.found &&
        e.providerId == online.providerId &&
        e.remoteId == online.remoteId,
  );
  if (row == null) return;
  ref
      .read(wordTimesRefreshProvider)
      .want(
        target,
        fetchedAt: row.fetchedAt,
        // A reading of another cut is not worth keeping over the right one.
        needReading:
            online.reading != null &&
            sameRecording(online, target.query.duration),
        rejected: rejected,
      );
}
