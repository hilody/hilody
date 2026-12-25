import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/widgets.dart'
    show AppLifecycleListener, AppLifecycleState, WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../database/state/database_providers.dart';
import '../../media/domain/remote_sources.dart';
import '../../media/domain/track_id.dart';
import '../../media/domain/track_info.dart';
import '../../plugins/state/plugin_actions_provider.dart';
import '../../plugins/state/remote_sources_provider.dart';
import '../../platform/state/settings_providers.dart';
import '../../platform/state/system_audio_provider.dart';
import '../data/db_song_speed_store.dart';
import '../data/start_guard.dart';
import '../domain/now_playing.dart';
import '../domain/playback_commands.dart';
import '../domain/playback_focus.dart';
import '../domain/playback_loading.dart';
import '../domain/playback_views.dart';
import '../domain/silence_resume_limits.dart';
import 'audio_engine_provider.dart';
import 'equalizer_sync.dart';
import 'listen_recorder_provider.dart';
import 'playback_settings_providers.dart';
import 'player_controller.dart';
import 'queue_row_infos.dart';
import 'replay_gain_sync.dart';
import 'player_ready.dart';
import 'saved_queue_recorder_provider.dart';
import 'silence_pause.dart';
import 'sleep_ticker_provider.dart';
import 'playback_data_providers.dart';

/// Keeps the engine's equalizer on the setting; the equalizer page previews a
/// drag through it.
final equalizerSyncProvider = Provider<EqualizerSync>((ref) {
  final sync = EqualizerSync(settings: ref.read(settingsStoreProvider));
  ref.onDispose(sync.dispose);
  return sync;
});

/// The player. Created by [nowPlayingProvider] and by commands, never while a
/// widget builds. The engine inside is made on the first load.
///
/// Dependencies are read, not watched: a rebuild of one of them (the focus
/// provider, the media bridge) must not dispose the controller and drop the
/// queue and the engine. Focus is asked through a live link to the current
/// provider value, and the media bridge is attached again if it is rebuilt.
final playerControllerProvider = Provider<PlayerController>((ref) {
  final store = ref.read(settingsStoreProvider);
  // ReplayGain follows the queue and the settings, and is handed every engine
  // the controller makes (the controller creates it lazily).
  final replayGain = ReplayGainSync(
    settings: store,
    loaded: () => ref.mounted ? ref.read(queueRowInfosProvider) : const {},
    load: (ids) => ref.mounted
        ? ref.read(queueRowInfoLoaderProvider)(ids)
        : Future.value(const <TrackInfo>[]),
  );
  final equalizer = ref.read(equalizerSyncProvider);
  final makeEngine = ref.read(audioEngineFactoryProvider);
  final controller = PlayerController(
    repo: ref.read(queueRepositoryProvider),
    resolver: ref.read(playableResolverProvider),
    settings: store,
    songSpeeds: DbSongSpeedStore(ref.read(appDatabaseProvider)),
    engineFactory: () {
      final engine = makeEngine();
      replayGain.attach(engine);
      equalizer.attach(engine);
      return engine;
    },
    focus: LiveFocus(ref),
    periodic: ref.read(sleepTickerProvider),
    titles: ref.read(trackTitleLookupProvider),
    listens: ref.read(listenRecorderProvider),
    remote: ref.read(remotePlaybackProvider),
    durations: ref.read(remoteDurationStoreProvider),
    fileCheck: ref.read(localFileCheckProvider),
    startGuard: _startGuardOf(ref),
    // Android: the phone's volume is the level; the engine plays at 100
    // unless the own-volume setting is on.
    systemVolume: ref.read(systemAudioProvider).available,
  );
  // The guard needs the state of the plugin sources at the first play: start
  // reading it now, so it is normally loaded by then.
  _startSourcesIn(ref);
  // Registered before the controller's dispose: the subscription is cancelled
  // first, then the controller closes its streams. The recorder outlives the
  // controller and is stopped by its own provider.
  final recorder = ref.read(savedQueueRecorderProvider);
  final replacedSub = controller.queueReplaced.listen(recorder.onReplaced);
  ref.onDispose(() => unawaited(replacedSub.cancel()));
  _watchSilence(ref, controller);
  // Riverpod runs callbacks in registration order. Stop listening before
  // the player closes its transport stream.
  ref.onDispose(controller.dispose);
  replayGain.watch(controller.queueView);
  ref.onDispose(replayGain.dispose);
  ref.onDispose(equalizer.detach);
  ref.listen<AsyncValue<int>>(queueTracksChangedProvider, (_, next) {
    if (next is! AsyncData<int>) return;
    replayGain.tracksChanged();
    ref.read(mediaSessionBridgeProvider).tracksChanged();
  });
  ref.listen(
    mediaSessionBridgeProvider,
    (_, bridge) => bridge.attach(controller),
    fireImmediately: true,
  );
  return controller;
});

void _watchSilence(Ref ref, PlayerController controller) {
  final audio = ref.read(systemAudioProvider);
  bool shown(AppLifecycleState? state) =>
      state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
  final pause = SilencePause(
    controller: controller,
    systemAudio: audio,
    enabled: () => ref.mounted && ref.read(pauseAtSilenceProvider),
    limit: () => ref.mounted
        ? silenceResumeLimit(ref.read(resumeAfterSilenceMinProvider))
        : Duration.zero,
    ownCounts: () =>
        !audio.available || (ref.mounted && ref.read(ownVolumeSettingProvider)),
  );
  ref.listen(pauseAtSilenceProvider, (_, _) => pause.settingsChanged());
  ref.listen(resumeAfterSilenceMinProvider, (_, _) => pause.settingsChanged());
  ref.listen(ownVolumeSettingProvider, (_, _) => pause.settingsChanged());

  void onStateChange(AppLifecycleState? state) {
    pause.appShown(shown(state));
  }

  // Only Android has system events that may arrive after the app was
  // frozen. Own-volume commands on desktop and iOS are always live.
  if (Platform.isAndroid) {
    onStateChange(WidgetsBinding.instance.lifecycleState);
    final lifecycle = AppLifecycleListener(onStateChange: onStateChange);
    ref.onDispose(lifecycle.dispose);
  }
  ref.onDispose(pause.dispose);
}

final _log = Logger('start_guard');

/// How long a play waits for the state of the plugin sources when its list
/// holds online songs only. Tests override it.
final startGuardWaitProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 2),
);

/// The install ids the player's own gate locks now (Pro state, folders on
/// disk, last-used sources): what the start guard asks. A provider so a screen
/// test can answer it without the plugin services behind it.
final startLockedIdsProvider = Provider<Future<Set<String>> Function()>(
  (ref) =>
      () => ref.mounted
      ? ref.read(pluginActionsProvider).gate.lockedIds()
      : Future.value(const <String>{}),
);

/// Starts the plugin source state loading. A failing read is the guard's
/// business at the first play, not the player's at its creation.
void _startSourcesIn(Ref ref) {
  try {
    ref.read(remoteSourcesProvider);
  } on Object catch (e) {
    _log.warning('starting the source state failed: ${e.runtimeType}');
  }
}

/// The start guard of the player: reads the rows of the list in chunks and
/// asks for the plugin sources only for a list of online songs. Then it waits,
/// inside one [startGuardWaitProvider] limit, for the plugin rows (before
/// them every song reads as playable) and for the install ids the player's
/// own gate locks: the lock never comes from `RemoteSources`, so the guard
/// agrees with what the player itself would skip. An error or the limit lets
/// the play through, and so does a state that is still unknown.
StartGuard _startGuardOf(Ref ref) {
  Future<StartSources?> loaded() async {
    if (!ref.mounted) return null;
    try {
      ref.read(remoteSourcesProvider);
      final locked = await (() async {
        await ref.read(streamingPluginRowsProvider.future);
        return ref.read(startLockedIdsProvider)();
      })().timeout(ref.read(startGuardWaitProvider));
      if (!ref.mounted) return null;
      final sources = ref.read(remoteSourcesProvider);
      if (sources == RemoteSources.unknown) return null;
      return StartSources(sources: sources, locked: locked);
    } on Object catch (e) {
      _log.warning('waiting for the source state failed: ${e.runtimeType}');
      return null;
    }
  }

  return (tracks, startIndex) {
    if (!ref.mounted) return Future.value();
    return checkStart(
      tracks: tracks,
      startIndex: startIndex,
      loadRows: (ids) => ref.mounted
          ? loadStartRows(ref.read(appDatabaseProvider), ids)
          : Future.value(const <StartRow>[]),
      sources: loaded,
    );
  };
}

/// Audio focus through whatever [playbackFocusProvider] holds now.
@visibleForTesting
class LiveFocus implements PlaybackFocus {
  LiveFocus(this._ref);

  final Ref _ref;

  @override
  Future<bool> activate() => _ref.mounted
      ? _ref.read(playbackFocusProvider).activate()
      : Future.value(false);

  @override
  Future<void> deactivate() => _ref.mounted
      ? _ref.read(playbackFocusProvider).deactivate()
      : Future.value();
}

/// The player's command surface for the library and screens.
final playbackCommandsProvider = Provider<PlaybackCommands>(
  (ref) => ref.watch(playerControllerProvider),
);

/// What is loaded now. Never watch it whole from a list: use the narrow
/// providers below so a play/pause or track change rebuilds only what changed.
final nowPlayingProvider = StreamProvider<NowPlaying>(
  (ref) => ref.watch(playerControllerProvider).nowPlaying,
);

/// The current entry once the engine has loaded it and play intent is active;
/// null while idle, paused or still opening.
final openedPlayingProvider =
    StreamProvider<({int entryId, TrackId trackId, int loadId})?>(
      (ref) => ref.watch(playerControllerProvider).openedPlaying,
    );

/// The speed, ownership and volume published together by the player.
final transportViewProvider = StreamProvider<TransportView>(
  (ref) => ref.watch(playerControllerProvider).transport,
);

/// Speed heard now. Reading a speed before the shell attaches the player
/// must not create it in a widget build.
final activeSpeedProvider = Provider<double>((ref) {
  if (ref.watch(playerCreatedProvider)) {
    final active = ref.watch(
      transportViewProvider.select((t) => t.value?.speed),
    );
    if (active != null) return active;
  }
  return ref.watch(speedProvider);
});

/// Whether the player waits for sound, and whether to show it (0.5 s of
/// silence passed). Changes rarely; ticks live in the position provider.
final playbackLoadingProvider = StreamProvider<PlaybackLoading>(
  (ref) => ref.watch(playerControllerProvider).loading,
);

/// Rebuilds only the tiles whose answer changes. Families never auto-dispose
/// in Riverpod 3 unless asked, so every per-tile family is `isAutoDispose`.
final isCurrentTrackProvider = Provider.family<bool, TrackId>(
  (ref, id) =>
      ref.watch(nowPlayingProvider.select((n) => n.value?.trackId == id)),
  isAutoDispose: true,
);

/// Whether a track is loaded. False until the player exists
/// ([playerCreatedProvider]): reading [nowPlayingProvider] earlier would
/// create the player while a widget builds. The restored session shows as soon
/// as the player publishes it.
final hasCurrentTrackProvider = Provider<bool>((ref) {
  if (!ref.watch(playerCreatedProvider)) return false;
  return ref.watch(
    nowPlayingProvider.select((n) => n.value?.hasTrack ?? false),
  );
});

final isPlayingProvider = Provider<bool>(
  (ref) =>
      ref.watch(nowPlayingProvider.select((n) => n.value?.playing ?? false)),
);
