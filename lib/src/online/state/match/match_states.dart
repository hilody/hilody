import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../database/state/database_providers.dart';
import '../../../library/state/browse/song_list_providers.dart'
    show trackRowLoaderProvider;
import '../../../library/state/play/play_requests.dart';
import '../../../library/state/scan/read_rules_settings.dart';
import '../../../library/state/track_search_provider.dart';
import '../../../media/domain/play_context.dart';
import '../../../media/domain/remote_sources.dart';
import '../../../media/domain/track_id.dart';
import '../../../playback/domain/queue_state.dart';
import '../../../playback/state/playback_providers.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../../plugins/state/remote_sources_provider.dart';
import '../../data/match/play_match_store.dart';
import '../../data/match/play_matcher.dart';
import '../../domain/failure/online_failure.dart';
import '../../domain/match/play_candidate.dart';
import '../../domain/match/play_result.dart';
import '../../domain/tracks/online_play_context.dart';
import '../online_data_providers.dart';
import '../source/playing_sources_provider.dart';

export '../../data/match/play_match_store.dart' show MatchedTrack, StoredMatch;

final _log = Logger('online.match');

final playMatchStoreProvider = Provider<PlayMatchStore>(
  (ref) => PlayMatchStore(
    ref.watch(appDatabaseProvider),
    ref.watch(onlineTrackWriterProvider),
    ref.watch(pluginRowsProvider),
    loadRows: ref.watch(trackRowLoaderProvider),
    remoteSources: () => ref.read(remoteSourcesProvider),
  ),
);

/// One per container: what it learnt about the sources lasts the session.
final playMatcherProvider = Provider<PlayMatcher>(
  (ref) => PlayMatcher(
    store: ref.watch(playMatchStoreProvider),
    search: ref.watch(trackSearchProvider),
    loadRows: ref.watch(trackRowLoaderProvider),
    remoteSources: () => ref.read(remoteSourcesProvider),
    client: ref.watch(streamingRunClientProvider),
    splitRules: () => ref.read(currentReadRulesProvider).artistSplit,
  ),
);

/// `PlayerController.overrules`, behind a provider so a test needs no player.
final playOverrulesProvider = Provider<ValueListenable<int>>(
  (ref) => ref.watch(playerControllerProvider).overrules,
);

/// `PlayerController.playNow`, behind a provider as [playOverrulesProvider].
final playNowProvider =
    Provider<Future<void> Function(TrackId id, {int? replacing})>(
      (ref) => ref.watch(playerControllerProvider).playNow,
    );

/// What the list feeder reads of the player's queue, live: a stream value can
/// be a command behind.
typedef PlayQueue = ({
  PlayContext? Function() context,
  QueueState Function() state,
  int Function() pauses,
  // A function: each stream of the player's view can be listened to once.
  Stream<Object?> Function() changes,
});

/// Behind a provider as [playOverrulesProvider].
final playQueueProvider = Provider<PlayQueue>((ref) {
  final player = ref.watch(playerControllerProvider);
  return (
    context: () => player.context,
    state: () => player.queueState,
    changes: () => player.queueView,
    pauses: () => player.pauses,
  );
});

/// Asked later: false once the user paused or stopped, or the queue was
/// replaced, since this was called. A list still looking for its first song
/// then plays nothing.
bool Function() playerUntouched(ProviderContainer container) {
  final overrules = container.read(playOverrulesProvider);
  final queue = container.read(playQueueProvider);
  final before = (overrules.value, queue.pauses(), queue.context());
  return () =>
      overrules.value == before.$1 &&
      queue.pauses() == before.$2 &&
      identical(queue.context(), before.$3);
}

/// The song each version was last started for in this session, in the words of
/// its own source: one version may serve several songs, and is not named as
/// they are.
final startedSongsProvider =
    Provider<Map<TrackId, ({PlayKey key, WantedSong wanted})>>((_) => {});

/// The remembered versions of one view-only source's songs: one stream for all
/// its rows.
final matchedTracksProvider = StreamProvider.autoDispose
    .family<Map<String, MatchedTrack>, String>(
      (ref, installId) =>
          ref.watch(playMatchStoreProvider).watchMatched(installId),
    );

/// What this session knows about one song, beyond what is remembered.
sealed class MatchEntry {
  const MatchEntry();
}

final class MatchFinding extends MatchEntry {
  MatchFinding({this.saving = false});

  /// A lookup that will not play: a tap on the same song starts its own.
  final bool saving;

  final cancel = RunCancel();
}

/// A lookup that found nothing to play without asking; [sources] are the ones
/// it was made with.
final class MatchPending extends MatchEntry {
  const MatchPending(this.versions, this.failed, this.sources);

  final List<PlayMatch<PlayVersion>> versions;
  final Map<String, OnlineFailure> failed;
  final List<String> sources;
}

/// What the screen that asked has to do next.
sealed class MatchOutcome {
  const MatchOutcome();
}

/// Handed to the player; [started] false = it kept its queue and said why.
final class MatchPlayed extends MatchOutcome {
  const MatchPlayed(this.started);

  final bool started;
}

/// A version to save; nothing was played.
final class MatchFound extends MatchOutcome {
  const MatchFound(this.track);

  final TrackId track;
}

/// Open the sheet.
final class MatchAsk extends MatchOutcome {
  const MatchAsk(this.versions, this.failed);

  final List<PlayMatch<PlayVersion>> versions;
  final Map<String, OnlineFailure> failed;
}

final class MatchNoPlayer extends MatchOutcome {
  const MatchNoPlayer();
}

final class MatchOffline extends MatchOutcome {
  const MatchOffline();
}

final class MatchError extends MatchOutcome {
  const MatchError();
}

/// A newer play owns the player, or the song is already being looked up.
final class MatchIgnored extends MatchOutcome {
  const MatchIgnored();
}

/// The installs that play, best first, once they are read.
Future<List<String>> loadPlayingSources(
  ProviderContainer container, {
  Duration? limit,
}) {
  final done = Completer<List<String>>();
  final sub = container.listen(playingSourcesProvider, (_, next) {
    if (done.isCompleted) return;
    if (next.hasValue) {
      done.complete([for (final row in next.requireValue) row.installId]);
    } else if (next.hasError) {
      done.completeError(next.error!);
    }
  }, fireImmediately: true);
  return (limit == null ? done.future : done.future.timeout(limit))
      .whenComplete(sub.close);
}

/// Taps on songs of view-only sources: looks a version up and plays it unless
/// the user started something else meanwhile. It outlives the page.
class MatchController extends Notifier<Map<PlayKey, MatchEntry>> {
  @override
  Map<PlayKey, MatchEntry> build() {
    // What was learnt about a source's songs goes when the source goes.
    final sources = ref.container.listen(remoteSourcesProvider, (before, now) {
      bool removed(PlayKey key) =>
          before?.nameOf(key.installId) != null &&
          now.stateOfInstall(key.installId) == TrackSourceState.removed;
      if (!state.keys.any(removed)) return;
      state = {
        for (final e in state.entries)
          if (!removed(e.key)) e.key: e.value,
      };
    });
    ref.onDispose(sources.close);
    return const {};
  }

  Future<MatchOutcome> play(
    PlayKey key,
    WantedSong wanted, {
    required String sourceName,
    OnlinePlayPage? page,
    bool shuffle = false,
    PlayContext? context,
  }) async {
    final entry = state[key];
    if (entry is MatchFinding && !entry.saving) return const MatchIgnored();
    final newest = _begin();
    final overrules = ref.read(playOverrulesProvider);
    final finding = MatchFinding();
    // A stored answer is shown again without looking.
    if (entry is! MatchPending) _set(key, finding);
    void giveUpIfOvertaken() {
      if (newest()) return;
      finding.cancel.cancel();
      _drop(key, finding);
    }

    // The container's: a provider nobody listens to has its own paused.
    final sub = ref.container.listen(
      playRequestsProvider,
      (_, _) => giveUpIfOvertaken(),
    );
    overrules.addListener(giveUpIfOvertaken);
    try {
      final sources = await loadPlayingSources(ref.container);
      if (!newest()) return const MatchIgnored();
      if (entry is MatchPending) {
        if (const ListEquality<String>().equals(entry.sources, sources)) {
          return MatchAsk(entry.versions, entry.failed);
        }
        _set(key, finding);
      }
      final result = await ref
          .read(playMatcherProvider)
          .match(key, wanted, sources: sources, cancel: finding.cancel);
      if (!newest() || finding.cancel.isCancelled) return const MatchIgnored();
      final outcome = _judge(key, result, sources);
      if (outcome case MatchFound(:final track)) {
        _drop(key, finding);
        ref.read(startedSongsProvider)[track] = (key: key, wanted: wanted);
        // No await since the check above.
        return await _start(
          track,
          context ?? onlinePlayContext(sourceName, page: page),
          shuffle: shuffle,
        );
      }
      return outcome;
    } on Object catch (e) {
      _log.warning('play of a match failed: ${e.runtimeType}');
      return newest() ? const MatchError() : const MatchIgnored();
    } finally {
      sub.close();
      overrules.removeListener(giveUpIfOvertaken);
      _drop(key, finding);
    }
  }

  /// One song of a list being played: nothing is played here, and the row
  /// shows how it goes. A [background] lookup waits its turn and never pauses
  /// the song playing from that source. [keep] as in [PlayMatcher.match].
  Future<PlayMatchResult> lookUp(
    PlayKey key,
    WantedSong wanted, {
    required List<String> sources,
    required bool background,
    required RunCancel cancel,
    bool keep = false,
  }) async {
    final finding = MatchFinding(saving: true);
    if (state[key] is! MatchFinding) _set(key, finding);
    try {
      final result = await ref
          .read(playMatcherProvider)
          .match(
            key,
            wanted,
            sources: sources,
            background: background,
            keep: keep,
            cancel: cancel,
          );
      if (ref.mounted && !cancel.isCancelled) {
        if (result is Matched) {
          if (state[key] is MatchPending) _set(key, null);
        } else {
          _judge(key, result, sources);
        }
      }
      return result;
    } finally {
      _drop(key, finding);
    }
  }

  /// A version of [wanted] to save (♥, a playlist, the queue): nothing is
  /// played, and no later play gives the lookup up.
  Future<MatchOutcome> find(PlayKey key, WantedSong wanted) async {
    final entry = state[key];
    final finding = MatchFinding(saving: true);
    if (entry == null) _set(key, finding);
    try {
      final sources = await loadPlayingSources(ref.container);
      if (entry is MatchPending &&
          const ListEquality<String>().equals(entry.sources, sources)) {
        return MatchAsk(entry.versions, entry.failed);
      }
      final result = await ref
          .read(playMatcherProvider)
          .match(key, wanted, sources: sources, keep: true);
      final outcome = _judge(key, result, sources);
      // An older "not sure" is answered now.
      if (outcome is MatchFound && state[key] is MatchPending) _set(key, null);
      return outcome;
    } on Object catch (e) {
      _log.warning('lookup to save a song failed: ${e.runtimeType}');
      return const MatchError();
    } finally {
      _drop(key, finding);
    }
  }

  /// Remembers the version the user picked. Null when cancelled; throws when
  /// it cannot be written.
  Future<TrackId?> remember(PlayKey key, PlayVersion version) async {
    final track = await ref.read(playMatcherProvider).choose(key, version);
    if (ref.mounted) _set(key, null);
    return track;
  }

  /// What a finished lookup asks of its caller; an unsure answer is kept.
  MatchOutcome _judge(
    PlayKey key,
    PlayMatchResult result,
    List<String> sources,
  ) {
    switch (result) {
      case Matched(:final track):
        return MatchFound(track);
      case Unsure(:final versions, :final failed):
        _set(key, MatchPending(versions, failed, sources));
        return MatchAsk(versions, failed);
      case NotFound(:final failed):
        // The source changed under the write.
        if (failed.values.any(
          (f) => f.kind == OnlineFailureKind.pluginChanged,
        )) {
          return const MatchError();
        }
        // "Not found" is only true when everyone answered.
        if (failed.isEmpty) {
          _set(key, MatchPending(const [], failed, sources));
        }
        return MatchAsk(const [], failed);
      case RateLimited(:final failed):
        return MatchAsk(const [], failed);
      case NoPlayer():
        return const MatchNoPlayer();
      case Offline():
        return const MatchOffline();
      case MatchAbandoned():
        return const MatchIgnored();
    }
  }

  /// The version the user picked in the sheet: remembered, then played unless
  /// something newer started while it was written.
  Future<MatchOutcome> choose(
    PlayKey key,
    PlayVersion version, {
    required String sourceName,
    OnlinePlayPage? page,
    WantedSong? wanted,
    PlayContext? context,
  }) async {
    final newest = _begin();
    try {
      final track = await remember(key, version);
      if (track == null || !newest()) return const MatchIgnored();
      if (wanted != null) {
        ref.read(startedSongsProvider)[track] = (key: key, wanted: wanted);
      }
      return await _start(
        track,
        context ?? onlinePlayContext(sourceName, page: page),
      );
    } on Object catch (e) {
      _log.warning('play of a picked version failed: ${e.runtimeType}');
      return const MatchError();
    }
  }

  /// Takes a play request, in the synchronous part of the caller; the answer
  /// says whether it is still the newest one and the player overruled nothing.
  bool Function() _begin() {
    final requests = ref.read(playRequestsProvider.notifier);
    final overrules = ref.read(playOverrulesProvider);
    // reuse-ok: play-request: contract site: number in the synchronous part, isNewest right before playTracks
    final request = requests.begin();
    final before = overrules.value;
    return () => requests.isNewest(request) && overrules.value == before;
  }

  Future<MatchOutcome> _start(
    TrackId track,
    PlayContext context, {
    bool shuffle = false,
  }) async => MatchPlayed(
    await ref
        .read(playbackCommandsProvider)
        // reuse-ok: play-start: one matched song, after the check of its caller
        .playTracks([track], startIndex: 0, shuffle: shuffle, context: context),
  );

  void _set(PlayKey key, MatchEntry? entry) => state = {
    for (final e in state.entries)
      if (e.key != key) e.key: e.value,
    key: ?entry,
  };

  void _drop(PlayKey key, MatchFinding finding) {
    if (ref.mounted && identical(state[key], finding)) _set(key, null);
  }
}

final matchControllerProvider =
    NotifierProvider<MatchController, Map<PlayKey, MatchEntry>>(
      MatchController.new,
    );

enum MatchPhase { finding, unsure, none, ok }

/// What one row of a view-only source shows. [track] is the remembered
/// version; [fromLibrary] or [sourceName] say where it plays from.
typedef RowMatch = ({
  MatchPhase phase,
  TrackId? track,
  bool fromLibrary,
  String? sourceName,
});

/// Null for a song never tapped, and for every song of a source that plays.
final rowMatchProvider = Provider.autoDispose.family<RowMatch?, PlayKey>((
  ref,
  key,
) {
  final capabilities = ref.watch(onlineCapabilitiesProvider(key.installId));
  if (capabilities == null || capabilities.plays) return null;
  final entry = ref.watch(matchControllerProvider.select((m) => m[key]));
  final matched = ref.watch(
    matchedTracksProvider(key.installId).select((m) => m.value?[key.itemId]),
  );
  final phase = switch (entry) {
    MatchFinding() => MatchPhase.finding,
    MatchPending(:final versions) =>
      versions.isEmpty ? MatchPhase.none : MatchPhase.unsure,
    null => matched == null ? null : MatchPhase.ok,
  };
  if (phase == null) return null;
  final install = matched?.targetInstall;
  return (
    phase: phase,
    track: matched?.track,
    fromLibrary: matched != null && install == null,
    // No name for a source that cannot play now: the row looks untouched.
    sourceName: install == null
        ? null
        : ref.watch(
            remoteSourcesProvider.select(
              (s) => s.stateOfInstall(install) == TrackSourceState.available
                  ? s.nameOf(install)
                  : null,
            ),
          ),
  );
});
