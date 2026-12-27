import 'package:collection/collection.dart';

import 'lyrics_source.dart';

/// What the lookup cache says about one source: the songs it answered, those
/// it had synced lyrics for, and those where they came with a length.
typedef SourceHistory = ({int answered, int synced, int timed});

/// [installed] in the order they are asked: the first source with no history,
/// so a new one gets tried; those with one, the most often synced first; the
/// other new ones last, so slow strangers cannot hold every place. Equal ones
/// keep the order of [installed].
List<LyricsSource> orderSources(
  List<LyricsSource> installed,
  Map<String, SourceHistory> history,
) {
  final unknown = <LyricsSource>[];
  final known = <LyricsSource>[];
  for (final s in installed) {
    final h = history[s.id];
    if (h == null) {
      unknown.add(s);
    } else {
      known.add(h.timed == 0 ? s.asNeverTimed() : s);
    }
  }
  // One extra answer each way, so 1 of 1 does not stand above 90 of 100.
  double score(LyricsSource s) =>
      (history[s.id]!.synced + 1) / (history[s.id]!.answered + 2);
  mergeSort<LyricsSource>(
    known,
    compare: (a, b) => score(b).compareTo(score(a)),
  );
  return [...unknown.take(1), ...known, ...unknown.skip(1)];
}
