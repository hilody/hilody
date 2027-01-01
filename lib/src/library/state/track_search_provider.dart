import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/state/database_providers.dart';
import '../../database/tables.dart' show SourceKind;
import '../../extension/state/registry_entries.dart' show CloudSourceEntry;
import '../../media/domain/track_id.dart';
import '../data/search/ai_source_filter_query.dart';
import '../data/search/track_lookup_query.dart';
import '../data/search/track_search_query.dart';
import '../domain/search/ai_source_filter.dart';
import '../domain/search/track_lookup.dart';
import '../domain/search/track_search.dart';

export '../domain/search/ai_source_filter.dart';
export '../domain/search/track_hit.dart';
export '../domain/search/track_lookup.dart';
export '../domain/search/track_search.dart';

/// The kinds of source whose songs may reach the AI: the device's files,
/// plugin songs and the cloud sources in [cloud] that share with AI. Every
/// other kind, one the app does not know included, is kept from it, and so are
/// the songs of a plugin with `metadata.aiAccess: false` (`sourceKindWhere`).
Set<String> aiSourceKinds(Iterable<CloudSourceEntry> cloud) => {
  SourceKind.local,
  SourceKind.plugin,
  for (final entry in cloud)
    if (entry.sharesWithAi) entry.source.kind,
};

/// [aiSourceKinds] of the running app; `runHilody` adds the registered
/// cloud sources.
final aiSourceKindsProvider = Provider<Set<String>>(
  (_) => aiSourceKinds(const []),
);

/// The shared track search backend (AI tools, search screen).
final trackSearchProvider = Provider<TrackSearch>(
  (ref) => TrackSearchQuery(ref.watch(appDatabaseProvider)),
);

/// Resolves track ids to visible tracks.
final trackLookupProvider = Provider<TrackLookup>(
  (ref) => TrackLookupQuery(ref.watch(appDatabaseProvider)),
);

/// [trackSearchProvider] for anything the AI reads.
final aiTrackSearchProvider = Provider<TrackSearch>(
  (ref) => TrackSearchQuery(
    ref.watch(appDatabaseProvider),
    kinds: ref.watch(aiSourceKindsProvider),
  ),
);

/// [trackLookupProvider] for anything the AI reads.
final aiTrackLookupProvider = Provider<TrackLookup>(
  (ref) => TrackLookupQuery(
    ref.watch(appDatabaseProvider),
    kinds: ref.watch(aiSourceKindsProvider),
  ),
);

/// What [aiSourceKindsProvider] leaves out.
final aiSourceFilterProvider = Provider<AiSourceFilter>(
  (ref) => AiSourceFilterQuery(
    ref.watch(appDatabaseProvider),
    ref.watch(aiSourceKindsProvider),
  ),
);

/// Whether the source of one track keeps it from the AI.
final aiBlockedTrackProvider = FutureProvider.autoDispose.family<bool, TrackId>(
  (ref, id) async =>
      (await ref.watch(aiSourceFilterProvider).blockedOf([id.value]))
          .isNotEmpty,
);
