import 'dart:async';
import 'dart:math';

import 'package:drift/drift.dart' show TableUpdateQuery, UpdateKind;
import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../library/state/scan/read_rules_settings.dart';
import '../../../database/state/database_providers.dart';
import '../../../media/domain/track_id.dart';
import '../../../playback/state/playback_providers.dart';
import '../../../playback/state/player_ready.dart';
import '../../../plugins/state/plugin_run_provider.dart';
import '../../../plugins/state/source_lyrics_port_provider.dart';
import '../../data/lyrics_parse_jobs.dart';
import '../../data/online/online_backoff.dart';
import '../../data/online/online_cache_store.dart';
import '../../data/online/online_lookups.dart';
import '../../data/online/online_row_mapper.dart' as rows;
import '../../data/online/playing_source_runs.dart';
import '../../data/online/pin_store.dart';
import '../../data/online/reject_store.dart';
import '../../data/online/lyrics_run_client.dart';
import '../../domain/online/lookup_outcome.dart';
import '../../domain/online/lookup_target.dart';
import '../../domain/online/lyrics_source.dart';
import '../../domain/online/online_cache_pick.dart';
import '../../domain/online/online_rows.dart';
import '../../domain/online/playing_run.dart';
import '../../domain/online/playing_source_row.dart';
import '../lyrics_choice_commands.dart';
import '../lyrics_settings.dart';
import 'lyrics_sources_provider.dart';
import 'playback_started_provider.dart';
import 'streaming_lyrics_sources_provider.dart';

Duration? _noRetry(int count, Object error) => null;

final onlineCacheStoreProvider = Provider<OnlineCacheStore>(
  (ref) => OnlineCacheStore(ref.watch(appDatabaseProvider)),
);
final pinStoreProvider = Provider<PinStore>(
  (ref) => PinStore(ref.watch(appDatabaseProvider)),
);
final rejectStoreProvider = Provider<RejectStore>(
  (ref) => RejectStore(ref.watch(appDatabaseProvider)),
);

/// Where large lyrics texts are parsed (off the UI isolate); tests run them
/// inline.
final lyricsParseRunnerProvider = Provider<IsolateRunner>(
  (ref) => runInIsolate,
);

/// A value in 0..1 for the backoff jitter; tests replace it.
final onlineRandomProvider = Provider<double Function()>(
  (ref) => Random().nextDouble,
);

/// The wall clock of the online lyrics code (the lyrics clock, as a time).
DateTime Function() lyricsNowOf(Ref ref) {
  final ms = ref.read(lyricsClockProvider);
  return () => DateTime.fromMillisecondsSinceEpoch(ms());
}

/// The in-memory failure backoff of the sources, shared by every lookup.
final onlineBackoffProvider = Provider<OnlineBackoff>(
  (ref) => OnlineBackoff(
    now: lyricsNowOf(ref),
    random: ref.read(onlineRandomProvider),
  ),
);

/// The runs of the track's own source for the UI: by item key, whether one
/// goes and how the last one failed.
class PlayingRunsNotifier extends Notifier<Map<String, PlayingRun>> {
  @override
  Map<String, PlayingRun> build() => const {};

  void publish(Map<String, PlayingRun> runs) {
    if (ref.mounted) state = runs;
  }
}

final playingRunsProvider =
    NotifierProvider<PlayingRunsNotifier, Map<String, PlayingRun>>(
      PlayingRunsNotifier.new,
    );

/// Which runs of the track's own source go now. Lives as long as the app: it
/// must outlast a rebuild of [onlineLookupsProvider] (which ends its walks,
/// and so its runs).
final playingSourceRunsProvider = Provider<PlayingSourceRuns>((ref) {
  final sink = ref.read(playingRunsProvider.notifier);
  return PlayingSourceRuns(onChanged: sink.publish);
});

/// Runs the lyrics scripts of the plugins.
final lyricsRunClientProvider = Provider<LyricsRunClient>(
  (ref) => LyricsRunClient(
    ref.watch(pluginRunnerProvider),
    run: ref.watch(lyricsParseRunnerProvider),
    sourceLyrics: ref.watch(sourceLyricsPortProvider),
  ),
);

/// How long a track stays playing before its automatic lookup starts.
final lookupDebounceProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 1),
);

/// Starts the timers of the lookups (the debounce and the restart of an idle
/// job); tests replace it to fire them by hand.
final lookupTimerProvider = Provider<TimerFactory>(
  (ref) =>
      (after, run) => Timer(after, run),
);

/// The recorded ends of automatic lookups by job key, for the resolution.
class LookupOutcomes extends Notifier<Map<String, LookupOutcome>> {
  @override
  Map<String, LookupOutcome> build() => const {};

  void publish(Map<String, LookupOutcome> outcomes) {
    if (ref.mounted) state = outcomes;
  }

  /// Forgets every end once the building code is done: the service that
  /// recorded them is gone, so they must not show any more.
  void clearSoon() => scheduleMicrotask(() {
    if (ref.mounted) state = const {};
  });
}

final lookupOutcomesProvider =
    NotifierProvider<LookupOutcomes, Map<String, LookupOutcome>>(
      LookupOutcomes.new,
    );

/// The automatic lookups of the app. A change of the sources (by value), of
/// the auto-search setting or of the loaded flag drops the recorded ends and
/// restarts what is running; a pause that starts or ends only rechecks, so the
/// questions to the other sources go on.
final onlineLookupsProvider = Provider<OnlineLookups>((ref) {
  // Only for the dispose path (guarded in the notifier); publishing reads the
  // notifier each time.
  final sink = ref.read(lookupOutcomesProvider.notifier);
  final lookups = OnlineLookups(
    client: ref.watch(lyricsRunClientProvider),
    cache: ref.watch(onlineCacheStoreProvider),
    rejects: ref.watch(rejectStoreProvider),
    backoff: ref.watch(onlineBackoffProvider),
    ownRuns: ref.watch(playingSourceRunsProvider),
    now: lyricsNowOf(ref),
    // The list for this track: its own source takes the place of the row.
    sources: (target) {
      final item = target.item;
      final own = item == null
          ? null
          : ref
                .read(streamingLyricsSourcesProvider)[item.installId]
                ?.withItem(item);
      return sourcesForTrack(ref.read(lyricsSourceListProvider), own);
    },
    started: (id) => ref.read(playbackStartedProvider) == id,
    // Read at each lookup: a change of the separators needs no restart.
    artistRules: () => ref.read(currentReadRulesProvider).artistSplit,
    debounce: ref.watch(lookupDebounceProvider),
    timer: ref.watch(lookupTimerProvider),
    parse: ref.watch(lyricsParseRunnerProvider),
    onOutcomes: (outcomes) {
      if (ref.mounted) {
        ref.read(lookupOutcomesProvider.notifier).publish(outcomes);
      }
    },
  );
  ref.onDispose(() {
    lookups.dispose();
    sink.clearSoon();
  });
  // By value: a recompute that changes no source (a plugin row touched, a
  // storage write) must not cancel and restart a running lookup.
  ref.listen(lyricsSourceListProvider, (previous, next) {
    if (previous != null && listEquals(previous, next)) return;
    final pauseOnly =
        previous != null &&
        listEquals(
          [for (final s in previous) s.withoutPause()],
          [for (final s in next) s.withoutPause()],
        );
    pauseOnly ? lookups.recheck() : lookups.reset();
  });
  ref.listen(streamingLyricsSourcesProvider, (previous, next) {
    if (previous != null && mapEquals(previous, next)) return;
    Map<String, Object> unpaused(Map<String, LyricsSource> sources) => {
      for (final e in sources.entries) e.key: e.value.withoutPause(),
    };
    final pauseOnly =
        previous != null && mapEquals(unpaused(previous), unpaused(next));
    pauseOnly ? lookups.recheck() : lookups.reset();
  });
  ref.listen(lyricsAutoSearchProvider, (_, _) => lookups.reset());
  ref.listen(lyricsSourcesLoadedProvider, (_, _) => lookups.reset());
  // Playback of a track began: its own source may be asked now.
  ref.listen(playbackStartedProvider, (_, next) {
    if (next != null) lookups.recheckOwnSources();
  });
  // A deleted cache row ("Xoá lời đã lưu", a reject) can make a source
  // open again. The lookup's own writes are inserts and never come here.
  final db = ref.watch(appDatabaseProvider);
  final deletes = db
      .tableUpdates(
        TableUpdateQuery.onTable(
          db.onlineLyrics,
          limitUpdateKind: UpdateKind.delete,
        ),
      )
      .listen((_) => lookups.recheck());
  ref.onDispose(deletes.cancel);
  return lookups;
});

/// Starts a timer; tests replace it to fire the wake-up by hand.
final lyricsWakeTimerProvider = Provider<TimerFactory>(
  (ref) =>
      (after, run) => Timer(after, run),
);

/// Keeps the lookup of [target] alive while something watches it (only the
/// resolution of the playing track does).
final lookupDriverProvider = Provider.autoDispose.family<void, LookupTarget>((
  ref,
  target,
) {
  final watch = ref.watch(onlineLookupsProvider).watch(target);
  ref.onDispose(watch.release);
});

/// The track the player has loaded; null before the player exists.
final playingTrackIdProvider = Provider<TrackId?>((ref) {
  if (!ref.watch(playerCreatedProvider)) return null;
  return ref.watch(nowPlayingProvider.select((n) => n.value?.trackId));
});

/// The kept copy of a track.
final lyricsPinProvider = StreamProvider.family<OnlinePick?, TrackId>(
  (ref, id) {
    final run = ref.watch(lyricsParseRunnerProvider);
    return ref
        .watch(pinStoreProvider)
        .watch(id)
        .asyncMap((row) async => row == null ? null : rows.pickOfRow(row, run));
  },
  isAutoDispose: true,
  retry: _noRetry,
);

/// The cached answers of the sources for a cache key.
final onlineCacheEntriesProvider =
    StreamProvider.family<List<OnlineCacheEntry>, String>(
      (ref, key) {
        final run = ref.watch(lyricsParseRunnerProvider);
        return ref
            .watch(onlineCacheStoreProvider)
            .watchByKey(key)
            .asyncMap(
              (list) async => [
                for (final row in list) await rows.entryOfRow(row, run),
              ],
            );
      },
      isAutoDispose: true,
      retry: _noRetry,
    );

/// What the user refused for a track.
final lyricsRejectsProvider = StreamProvider.family<RejectedResults, TrackId>(
  (ref, id) => ref.watch(rejectStoreProvider).watch(id).map((list) {
    final set = RejectedSet.of(list);
    return RejectedResults(refs: set.refs, hashes: set.hashes);
  }),
  isAutoDispose: true,
  retry: _noRetry,
);
