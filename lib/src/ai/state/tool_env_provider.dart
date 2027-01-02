import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../database/state/database_providers.dart';
import '../../library/state/history/history_providers.dart';
import '../../library/state/library_overview_provider.dart';
import '../../library/state/play/play_requests.dart';
import '../../library/state/playlists/playlist_providers.dart';
import '../../library/state/track_search_provider.dart';
import '../../lyrics/domain/lyrics_status.dart';
import '../../lyrics/state/stored_track_lyrics_provider.dart';
import '../../media/domain/track_id.dart';
import '../../online/domain/contract/source_scripts.dart';
import '../../online/domain/source/source_list.dart';
import '../../online/state/online_browse_providers.dart';
import '../../online/state/online_data_providers.dart';
import '../../online/state/source/online_sources_provider.dart';
import '../../playback/state/playback_position_provider.dart';
import '../../playback/state/playback_providers.dart';
import '../../playback/state/playback_settings_providers.dart';
import '../../playback/state/queue_view_provider.dart';
import '../../playback/state/queue_row_infos.dart';
import '../../plugins/state/plugin_run_provider.dart';
import '../../plugins/state/plugin_store_providers.dart';
import '../data/source_port_impl.dart';
import '../data/tool_env_impl.dart';
import '../data/tool_env_player.dart';
import '../data/tool_env_write.dart';
import '../data/web_search_port_impl.dart';
import '../domain/tools/source_port.dart';
import '../domain/tools/tool_env.dart';
import 'web_search_choice.dart';

/// How the session builds its tool env; tests override it with fakes.
final toolEnvFactoryProvider = Provider<ToolEnv Function(Ref ref)>(
  (ref) => buildToolEnv,
);

/// The ports the assistant's tools use, wired on the live app state.
///
/// A plain function, not a provider: a provider value would keep its `ref`
/// in the port closures and fail after the provider rebuilt. The chat session
/// calls this each time it needs the env, with its own long-lived `ref`, and
/// every dependency is read at that moment (`read`, never `watch`).
///
/// `playContextLabel` (a localized string) and `turnUsage` (read from the
/// conversation's transcript) are set by the caller with `ToolEnv.copyWith`;
/// the defaults here are English text and "nothing used".
ToolEnv buildToolEnv(Ref ref) {
  final lookup = ref.read(aiTrackLookupProvider);
  final aiFilter = ref.read(aiSourceFilterProvider);
  return ToolEnv(
    aiFilter: aiFilter,
    library: LibraryPortImpl(
      trackSearch: ref.read(aiTrackSearchProvider),
      trackLookup: lookup,
      trackInfos: ref.read(queueRowInfoLoaderProvider),
      overviewReader: ref.read(libraryOverviewReaderProvider),
    ),
    playback: PlaybackPortImpl(
      readNowPlaying: () => ref.read(nowPlayingProvider.future),
      readPosition: () => ref.read(playbackPositionProvider.future),
      readQueue: () => ref.read(queueViewProvider.future),
      aiFilter: aiFilter,
    ),
    lyrics: LyricsPortImpl((id) => _storedLyrics(ref, id)),
    history: HistoryPortImpl(
      store: ref.read(historyStoreProvider),
      lookup: lookup,
      enabled: () async => ref.read(historyEnabledProvider),
      aiFilter: aiFilter,
    ),
    playlists: PlaylistsPortImpl(
      store: ref.read(playlistStoreProvider),
      lookup: lookup,
      aiFilter: aiFilter,
    ),
    playbackWrite: PlaybackWritePortImpl(
      playTracks: (visible, {required contextLabel, startIndex = 0}) {
        // The model's play call is a play request of its own.
        // reuse-ok: play-request: begin only: a newer play supersedes older pending requests; this path plays without its own isNewest check
        ref.read(playRequestsProvider.notifier).begin();
        return ref
            .read(playerControllerProvider)
            .playTracksForTool(
              visible,
              contextLabel: contextLabel,
              startIndex: startIndex,
            );
      },
      playNext: (tracks) => ref.read(playbackCommandsProvider).playNext(tracks),
      enqueue: (tracks) => ref.read(playbackCommandsProvider).enqueue(tracks),
      removeQueueEntries: (ids) =>
          ref.read(playerControllerProvider).removeEntriesForTool(ids),
      queueIsEmpty: () =>
          ref.read(playerControllerProvider).queueState.items.isEmpty,
    ),
    playlistsWrite: PlaylistsWritePortImpl(
      store: ref.read(playlistStoreProvider),
    ),
    sources: SourcePortImpl(
      readSources: () => _settledSources(ref),
      readScripts: (id) => _settledSourceScripts(ref, id),
      readPauses: () => ref.read(pluginPausesProvider),
      readPluginRows: () => ref.read(pluginRowsProvider),
      readConfigStore: () => ref.read(pluginConfigStoreProvider),
      readSearchClient: () => ref.read(streamingRunClientProvider),
      readBrowseClient: () => ref.read(onlineBrowseClientProvider),
      readTrackWriter: () => ref.read(onlineTrackWriterProvider),
      readDb: () => ref.read(appDatabaseProvider),
    ),
    web: WebSearchPortImpl(
      readPlugins: () => readWebPlugins(ref),
      readPluginRows: () => ref.read(pluginRowsProvider),
      readConfigStore: () => ref.read(pluginConfigStoreProvider),
      readPauses: () => ref.read(pluginPausesProvider),
      readRunner: () => ref.read(pluginRunnerProvider),
    ),
  );
}

/// Listens to [provider] until [settled] returns a record (null = still loading) (or the provider
/// errors), then closes the subscription. The providers read here are
/// auto-dispose and nothing in the chat listens to them, so a bare `read` of
/// their future lets them dispose mid-load (a `ProviderException`). A read
/// that does not settle within [timeout] answers [onTimeout], or throws a
/// `TimeoutException` when that is null. The subscription is always closed.
Future<T> _settledRead<S, T>(
  Ref ref,
  ProviderListenable<S> provider, {
  required ({T value})? Function(S value) settled,
  required Duration timeout,
  T Function()? onTimeout,
}) async {
  final done = Completer<T>();
  final sub = ref.container.listen<S>(
    provider,
    (_, next) {
      if (done.isCompleted) return;
      try {
        final v = settled(next);
        if (v != null) done.complete(v.value);
      } catch (e, s) {
        done.completeError(e, s);
      }
    },
    fireImmediately: true,
    onError: (e, s) {
      if (!done.isCompleted) done.completeError(e, s);
    },
  );
  try {
    return await done.future.timeout(timeout, onTimeout: onTimeout);
  } finally {
    sub.close();
  }
}

/// The stored lyrics of [id], once they have left loading. Never starts an
/// online lookup. A read that does not settle in time answers loading.
Future<TrackLyrics> _storedLyrics(Ref ref, TrackId id) =>
    _settledRead<TrackLyrics, TrackLyrics>(
      ref,
      storedTrackLyricsProvider(id),
      settled: (next) => next is LyricsLoading ? null : (value: next),
      timeout: const Duration(seconds: 5),
      onTimeout: () => const LyricsLoading(),
    );

/// Settled view of installed streaming sources; times out after 5 s with a
/// non-reported [SourcePortUnavailable].
Future<OnlineSourcesView> _settledSources(Ref ref) async {
  try {
    return await _settledRead<AsyncValue<OnlineSourcesView>, OnlineSourcesView>(
      ref,
      onlineSourcesProvider,
      settled: (next) => next.isLoading ? null : (value: next.requireValue),
      timeout: const Duration(seconds: 5),
    );
  } on TimeoutException {
    throw const SourcePortUnavailable('source list not ready, try again');
  }
}

/// Settled declared scripts of [installId]; times out after 5 s as loading.
Future<SourceScripts> _settledSourceScripts(Ref ref, String installId) =>
    _settledRead<SourceScripts, SourceScripts>(
      ref,
      onlineSourceScriptsProvider(installId),
      settled: (next) => next is SourceScriptsLoading ? null : (value: next),
      timeout: const Duration(seconds: 5),
      onTimeout: () => const SourceScriptsLoading(),
    );

/// [_settledRead] for tests (timeout and error paths).
@visibleForTesting
Future<T> settledReadForTest<S, T>(
  Ref ref,
  ProviderListenable<S> provider, {
  required ({T value})? Function(S value) settled,
  required Duration timeout,
  T Function()? onTimeout,
}) => _settledRead<S, T>(
  ref,
  provider,
  settled: settled,
  timeout: timeout,
  onTimeout: onTimeout,
);
