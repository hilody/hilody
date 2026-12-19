import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/state/database_providers.dart';
import '../../data/membership/membership_repository.dart';
import '../../data/membership/saved_item_store.dart';
import '../../domain/membership/library_membership.dart';
import '../../domain/membership/saved_items.dart';

final libraryMembershipProvider = Provider<LibraryMembership>(
  (ref) => MembershipRepository(ref.watch(appDatabaseProvider)),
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
