import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../media/domain/track_id.dart';
import '../../../plugins/state/remote_sources_provider.dart';
import '../../domain/lyrics_facts.dart';
import '../../domain/online/lookup_target.dart';
import '../../domain/online/lyrics_source.dart';
import '../lyrics_facts_provider.dart';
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

/// The track's own source when its streaming plugin was removed: only a name
/// and the item, so the lyrics it cached before can still be shown. It is
/// never asked ([LyricsSource.enabled] false, [SourceProblem.broken]); null
/// while the plugin is installed, unknown, or the track has no item.
final removedPlayingSourceProvider = Provider.autoDispose
    .family<LyricsSource?, TrackId>((ref, id) {
      final item = ref.watch(
        lyricsFactsProvider(id).select((facts) => facts.value?.item),
      );
      if (item == null) return null;
      final rows = ref.watch(streamingPluginRowsProvider).value;
      final row = rows?.where((r) => r.installId == item.installId).firstOrNull;
      if (row == null || row.isLive) return null;
      return LyricsSource(
        id: row.installId,
        name: row.name,
        version: 0,
        origin: LyricsSourceOrigin.repo,
        enabled: false,
        problem: SourceProblem.broken,
        item: item,
      );
    });

/// The lookup target of a track: its tags, and its own source's item when the
/// track has one with lyrics ([playing]). Every caller builds it here, so
/// the job key is the same everywhere.
LookupTarget lookupTargetOf(LyricsFacts facts, LyricsSource? playing) =>
    LookupTarget(
      trackId: facts.trackId,
      query: facts.query,
      artists: facts.artists,
      item: playing?.item,
      videoTitle: facts.item != null,
    );
