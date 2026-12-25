import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/state/database_providers.dart';
import '../../extension/state/extension_providers.dart';
import '../../media/domain/track_id.dart';
import '../data/lyrics_facts_query.dart';
import '../domain/lyrics_facts.dart';

/// Riverpod 3 retries failed providers by default; a facts read that failed
/// is tried again the next time it is watched.
Duration? _noRetry(int count, Object error) => null;

/// The database facts of one track (paths, revisions, the user's choice).
final lyricsFactsProvider = StreamProvider.family<LyricsFacts?, TrackId>(
  (ref, id) => watchLyricsFacts(
    ref.watch(appDatabaseProvider),
    id,
    traitsOf: (kind) => cloudSourceTraitsOf(ref, kind),
  ),
  isAutoDispose: true,
  retry: _noRetry,
);
