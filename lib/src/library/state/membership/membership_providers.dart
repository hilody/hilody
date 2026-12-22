import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/state/database_providers.dart';
import '../../data/membership/membership_repository.dart';
import '../scan/album_grouping_settings.dart';
import '../../data/membership/saved_item_store.dart';
import '../../domain/membership/library_membership.dart';
import '../../domain/membership/saved_items.dart';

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

final excludedCountProvider = StreamProvider.autoDispose<int>(
  (ref) => ref.watch(libraryMembershipProvider).watchExcludedCount(),
);
