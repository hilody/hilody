import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_source_api/hilody_source_api.dart';

import '../../../../library/state/browse/song_list_providers.dart'
    show trackRowLoaderProvider;
import '../../../../library/state/cloud/browse/browse_track_writer_provider.dart';
import '../../../../library/state/cloud/browse/cloud_browse_providers.dart';
import '../../../../media/domain/track_info.dart';

/// The library row of [song], written through the writer play and the heart
/// use; null when it cannot be read back.
Future<TrackInfo?> resolveCloudTrack(
  ProviderContainer container,
  String accountUid,
  CloudSongItem song,
) async {
  final ids = await container.read(browseTrackWriterProvider).ensureTrack(
    accountUid,
    [song],
  );
  final infos = await container.read(trackRowLoaderProvider)(ids);
  return infos.firstOrNull;
}
