import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../database/state/database_providers.dart';
import '../../database/tables.dart' show SourceKind;
import '../../extension/domain/local_copies.dart';
import '../../extension/state/extension_providers.dart';
import '../../media/domain/cover_files.dart';
import '../../media/domain/remote_covers.dart'
    show DoneRemoteCoverLoad, remoteCoverOfTrack;
import '../../media/state/remote_covers_provider.dart';
import '../../platform/state/media_controls_provider.dart';
import '../../platform/state/media_permissions_provider.dart';
import '../../platform/state/platform_providers.dart';
import '../../plugins/state/plugin_actions_provider.dart'
    show multiStreamingFeature;
import '../data/track_info_rows.dart';
import '../data/chosen_version_resolver.dart';
import '../data/db_track_title_lookup.dart';
import '../data/play_log_writer.dart';
import '../data/remote_duration_writer.dart';
import '../data/local_copy_resolver.dart';
import '../data/local_file_check_io.dart';
import '../data/playable_resolver.dart';
import '../data/queue_repository.dart';
import '../domain/local_file_check.dart';
import '../domain/playable.dart';
import '../domain/playback_focus.dart';
import '../domain/remote_duration_store.dart';
import '../domain/remote_playback.dart';
import '../domain/track_bytes.dart';
import '../domain/track_title_lookup.dart';
import 'media_session_bridge.dart';
import 'start_sources.dart';

/// Data-layer pieces of the player. They read the database provider, which a
/// bare container does not have: reading them there throws inside Riverpod.
final queueRepositoryProvider = Provider<QueueRepository>(
  (ref) => QueueRepository(ref.watch(appDatabaseProvider)),
);

final pluginRemotePlaybackProvider = Provider<RemotePlayback>(
  (ref) => const NoRemotePlayback(),
);

final cloudRemotePlaybackProvider = Provider<RemotePlayback>(
  (ref) => const NoRemotePlayback(),
);

/// The online module overrides it (lib/hilody.dart); default: remote rows
/// cannot play. App-lifetime: never autoDispose, watches nothing, never
/// rebuilt; every reader uses `ref.read` (controller and engine keep the
/// instance).
final remotePlaybackProvider = Provider<RemotePlayback>(
  (ref) => const NoRemotePlayback(),
);

/// The app's own way to the bytes of remote tracks. The library module
/// overrides it for cloud accounts (lib/hilody.dart); default: nothing can be
/// opened.
final baseTrackBytesProvider = Provider<TrackBytes>(
  (ref) => const NoTrackBytes(),
);

/// What callers open bytes with. An extension may override it and hand the
/// other tracks to [baseTrackBytesProvider].
final trackBytesProvider = Provider<TrackBytes>(
  (ref) => ref.watch(baseTrackBytesProvider),
);

/// Local copies kept by an extension; null when no extension keeps any.
/// The app root overrides it from the extension registry.
final localCopiesProvider = Provider<LocalCopies?>((ref) => null);

/// [LocalCopies.ready], read again after each change. Rows select their own
/// track from it, so a change rebuilds only the rows it is about.
final localCopiesReadyProvider = Provider.autoDispose<Map<int, LocalCopyFile>>((
  ref,
) {
  final copies = ref.watch(localCopiesProvider);
  if (copies == null) return const {};
  final sub = copies.changes.listen((_) => ref.invalidateSelf());
  ref.onDispose(sub.cancel);
  return copies.ready;
});

/// Whether a locked plugin still plays [trackId]: it has a local copy and the
/// licence has only lapsed, as with a cloud source.
final playsLockedCopyProvider = Provider.autoDispose.family<bool, int>(
  (ref, trackId) =>
      ref.watch(
        localCopiesReadyProvider.select((m) => m.containsKey(trackId)),
      ) &&
      ref.watch(featureLapsedProvider(multiStreamingFeature)),
);

final playableResolverProvider = Provider<PlayableResolver>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final inner = LocalPlayableResolver(
    db,
    remote: ref.read(remotePlaybackProvider),
    // Read, not watched: the resolver lives as long as the app.
    blockOf: (kind) =>
        ref.mounted ? ref.read(cloudSourceBlockProvider(kind)) : null,
  );
  final copies = ref.watch(localCopiesProvider);
  return ChosenVersionResolver(
    copies == null
        ? inner
        : LocalCopyResolver(
            inner,
            db,
            copies: copies,
            dataDir: ref.watch(appPathsProvider).dataDir.path,
            lapsed: (kind) =>
                ref.mounted &&
                ref.read(
                  kind == SourceKind.plugin
                      ? featureLapsedProvider(multiStreamingFeature)
                      : cloudSourceLapsedProvider(kind),
                ),
            lockedPlugins: () => ref.mounted
                ? ref.read(startLockedIdsProvider)()
                : Future.value(const <String>{}),
          ),
    db,
    sources: () => loadStartSources(ref),
  );
});

final playLogWriterProvider = Provider<PlayLogWriter>(
  (ref) => PlayLogWriter(ref.watch(appDatabaseProvider)),
);

final remoteDurationStoreProvider = Provider<RemoteDurationStore>(
  (ref) => RemoteDurationWriter(ref.watch(appDatabaseProvider)),
);

final localFileCheckProvider = Provider<LocalFileCheck>(
  (ref) =>
      (path) => checkLocalFile(
        path,
        audioBlocked: () async =>
            (await ref.read(mediaPermissionsProvider).status()).audioBlocked,
      ),
);

final trackTitleLookupProvider = Provider<TrackTitleLookup>(
  (ref) => DbTrackTitleLookup(ref.watch(appDatabaseProvider)),
);

/// The link between the player and the system media controls. It reads the
/// database and the cache folder only when it builds an item, so a container
/// without them (a bare test) can still create it.
final mediaSessionBridgeProvider = Provider<MediaSessionBridge>((ref) {
  final bridge = MediaSessionBridge(
    controls: ref.read(mediaControlsProvider),
    infoOf: (id) async => ref.mounted
        ? (await loadTrackInfos(ref.read(appDatabaseProvider), [
            id,
          ])).firstOrNull
        : null,
    artPathOf: (key) {
      if (!ref.mounted) return null;
      final path = p.join(
        ref.read(appPathsProvider).cacheDir.path,
        coverRelativePath(key, CoverSize.full),
      );
      return File(path).existsSync() ? path : null;
    },
    remoteArtOf: (remote) => ref.mounted
        ? ref
              .read(remoteCoversProvider)
              .load(remoteCoverOfTrack(remote), urgent: true)
        : DoneRemoteCoverLoad(),
    startOnRestore: Platform.isLinux,
  );
  ref.onDispose(bridge.dispose);
  return bridge;
});

/// Audio focus: the media-controls bridge asks the system (Android, iOS) or
/// grants (Linux). A test overrides it.
final playbackFocusProvider = Provider<PlaybackFocus>(
  (ref) => ref.watch(mediaSessionBridgeProvider),
);
