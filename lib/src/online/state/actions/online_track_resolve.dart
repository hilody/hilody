import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../library/state/browse/song_list_providers.dart'
    show trackRowLoaderProvider;
import '../../../media/domain/track_id.dart';
import '../../../media/domain/track_info.dart';
import '../../domain/contract/online_card.dart';
import '../match/match_states.dart' show playMatchStoreProvider;
import '../online_data_providers.dart';

/// Turns an online card into the library row the song info reads.
///
/// Writes the row of [card] through the same writer the heart and play use
/// (idempotent), then loads it. Only the caller's explicit tap runs this;
/// opening a menu writes nothing. A row written for a card that is never
/// favourited, queued or played has no reference left and the cleanup of
/// unreferenced remote rows (`collectOrphanTracks`, grace `remoteGraceMs` =
/// 24 h) removes it.
///
/// Throws `OnlineWriteRefused` when the plugin is gone and returns null when
/// the row cannot be read back.
Future<TrackInfo?> resolveOnlineTrack(
  ProviderContainer container,
  String installId,
  OnlineCard card,
) async {
  final List<TrackId> ids;
  if (container.read(onlineCapabilitiesProvider(installId))?.plays == false) {
    // A view-only song has no row of its own, and reading it looks nothing up.
    final match = await container.read(playMatchStoreProvider).matchedOf((
      installId: installId,
      itemId: card.id,
    ));
    if (match == null) return null;
    ids = [match.track];
  } else {
    ids = await container.read(onlineTrackWriterProvider).upsertCards(
      installId,
      [card],
    );
  }
  final infos = await container.read(trackRowLoaderProvider)(ids);
  return infos.firstOrNull;
}
