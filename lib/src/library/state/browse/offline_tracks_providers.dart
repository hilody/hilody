import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/database.dart' show SourceKind;
import '../../../database/state/database_providers.dart';
import '../../../extension/domain/cloud_source_block.dart';
import '../../../extension/state/extension_providers.dart';
import '../../../media/domain/remote_sources.dart';
import '../../../media/domain/remote_track_info.dart';
import '../../../media/domain/track_id.dart';
import '../../../platform/state/network_cost_provider.dart';
import '../../../playback/state/cloud_account_resolver.dart';
import '../../../playback/state/playback_data_providers.dart';
import '../../../playback/state/playback_providers.dart';
import '../../../playback/state/stream_store_provider.dart';
import '../../../plugins/state/remote_sources_provider.dart';
import '../../data/browse/online_tracks_query.dart';
import '../../data/browse/throttled_query.dart';
import 'song_list_providers.dart';

/// Online songs while there is no network: [waiting] are dimmed only for that,
/// [kept] still play from their local copy. A song that cannot play for
/// another reason is in neither, nor is one the stream cache holds whole: it
/// plays, but the user did not keep it.
typedef OfflineTracks = ({Set<TrackId> waiting, Set<TrackId> kept});

final _onlineRowsProvider = StreamProvider.autoDispose<List<OnlineTrackRow>>((
  ref,
) {
  final db = ref.watch(appDatabaseProvider);
  return throttledQuery(
    db,
    {db.tracks, db.sources},
    () => onlineTracks(db),
    interval: ref.watch(browseRefreshIntervalProvider),
  );
});

/// Null while there is a network (nothing is queried then) or nothing is known
/// yet.
final offlineTracksProvider = Provider.autoDispose<OfflineTracks?>((ref) {
  if (!ref.watch(networkOfflineProvider)) return null;
  final rows = ref.watch(_onlineRowsProvider).value;
  if (rows == null) return null;
  final sources = ref.watch(remoteSourcesProvider);
  final copies = ref.watch(localCopiesReadyProvider);
  final cached = ref.watch(cachedTrackIdsProvider).value ?? const {};
  final cloudWired = ref.watch(cloudAccountResolverProvider) != null;
  // The song that is really playing does not look blocked.
  final playing = ref.watch(isPlayingProvider)
      ? ref.watch(nowPlayingProvider.select((n) => n.value?.trackId))
      : null;
  final waiting = <TrackId>{};
  final kept = <TrackId>{};
  for (final row in rows) {
    final plugin = row.kind == SourceKind.plugin;
    if (plugin) {
      final root = row.root;
      if (root == null) continue;
      final remote = RemoteTrackInfo(
        sourceId: row.sourceId,
        installId: root,
        account: row.account,
        locator: '',
      );
      final state = sources.stateOf(remote);
      if (state != TrackSourceState.available &&
          !(state == TrackSourceState.locked &&
              ref.watch(playsLockedCopyProvider(row.id)))) {
        continue;
      }
    } else if (!cloudWired || row.removed) {
      continue;
    } else if (ref.watch(cloudSourceBlockProvider(row.kind))
        case final block?) {
      // A blocked song does not wait for the network; a lapsed source still
      // plays the copies.
      if (block != CloudSourceBlock.locked ||
          !copies.containsKey(row.id) ||
          !ref.watch(cloudSourceLapsedProvider(row.kind))) {
        continue;
      }
    }
    final id = TrackId(row.id);
    if (copies.containsKey(row.id)) {
      kept.add(id);
    } else if (!(row.gone && !plugin) &&
        id != playing &&
        !cached.contains(row.id)) {
      waiting.add(id);
    }
  }
  return (waiting: waiting, kept: kept);
});
