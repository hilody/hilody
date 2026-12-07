import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../media/domain/track_id.dart';
import '../../domain/online/lyrics_source.dart';
import '../track_lyrics_providers.dart';
import 'streaming_lyrics_sources_provider.dart';

/// The track's own source as a lyrics source, carrying its item: its
/// streaming plugin when that is installed and declares `lyrics`. Null for a
/// local track, a removed source or a plugin without `lyrics`. It ignores
/// whether the track can play: a locked track keeps the source lyrics it has
/// cached, only the runs are stopped elsewhere.
final playingSourceProvider = Provider.autoDispose
    .family<LyricsSource?, TrackId>((ref, id) {
      final item = ref.watch(
        lyricsFactsProvider(id).select((facts) => facts.value?.item),
      );
      if (item == null) return null;
      final source = ref.watch(streamingLyricsSourcesProvider)[item.installId];
      return source?.withItem(item);
    });
