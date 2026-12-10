import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/state/database_providers.dart';
import '../../../media/domain/track_id.dart';
import '../../data/browse/song_type_ahead_query.dart';
import 'song_list_providers.dart';

/// Finds the first track of a song list whose sort text starts with a typed
/// prefix (null: none). The list is named by its [SongListKey], so the answer
/// always follows the scope, order and filter the page shows.
typedef SongTypeAhead = Future<TrackId?> Function(
  SongListKey key,
  String prefix,
);

/// The one-shot type-ahead read for song lists; tests override it.
final songTypeAheadProvider = Provider<SongTypeAhead>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (key, prefix) =>
      songTypeAhead(db, key.scope, key.sort, key.filter, prefix);
});
