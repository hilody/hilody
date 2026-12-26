import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/state/database_providers.dart';
import '../../../media/domain/track_id.dart';
import '../../../media/domain/track_info.dart';
import '../../../playback/data/track_info_rows.dart';
import '../../data/membership/membership_repository.dart';
import '../../data/membership/saved_item_store.dart';
import '../../domain/membership/library_membership.dart';
import '../../domain/membership/saved_items.dart';
import '../scan/album_grouping_settings.dart';

final libraryMembershipProvider = Provider<LibraryMembership>(
  (ref) => MembershipRepository(
    ref.watch(appDatabaseProvider),
    grouping: () => ref.read(currentAlbumGroupingProvider),
  ),
);

final savedItemsProvider = Provider<SavedItems>(
  (ref) => SavedItemStore(ref.watch(appDatabaseProvider)),
);

final excludedSongsProvider = StreamProvider.autoDispose<List<ExcludedSong>>(
  (ref) => ref.watch(libraryMembershipProvider).watchExcluded(),
);

/// Cover and names of the excluded songs, read in one batch for their list.
final excludedTrackInfosProvider =
    FutureProvider.autoDispose<Map<TrackId, TrackInfo>>((ref) async {
      final songs = await ref.watch(excludedSongsProvider.future);
      final infos = await loadTrackInfos(ref.watch(appDatabaseProvider), [
        for (final s in songs) s.id,
      ]);
      return {for (final i in infos) i.id: i};
    });

final excludedCountProvider = StreamProvider.autoDispose<int>(
  (ref) => ref.watch(libraryMembershipProvider).watchExcludedCount(),
);
