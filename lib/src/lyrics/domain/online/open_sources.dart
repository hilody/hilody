import 'lyrics_source.dart';
import 'online_cache_pick.dart';
import 'online_rows.dart';

/// Which sources a lookup of one track still has to ask.
class OpenSources {
  const OpenSources({
    required this.eligible,
    required this.open,
    required this.held,
  });

  /// Enabled sources that can be asked for this track, in the user's order.
  final List<LyricsSource> eligible;

  /// The [eligible] ones whose cache row does not close them yet.
  final List<LyricsSource> open;

  /// The track's own source is open but playback has not started: it is left
  /// out of [eligible] and [open] and is in no count or end until it has.
  final bool held;
}

/// The one place that says what is left to ask; the resolution and the job
/// both call it with the same kinds of input, so they cannot disagree.
///
/// 1. eligible: enabled, and the track's own source (it needs only the id) or
///    a lyrics plugin when the tags are [searchable];
/// 2. with a cached result on screen from index [shownAt]: only the track's
///    own source, and only when its index is below it;
/// 3. closed ones are dropped: a plugin by [isSourceClosed], the own source
///    by [isPlayingSourceClosed];
/// 4. the own source is held back until [started].
OpenSources openSources({
  required List<LyricsSource> sources,
  required List<OnlineCacheEntry> cache,
  required DateTime now,
  required Duration? duration,
  required RejectedResults rejected,
  required bool searchable,
  int? shownAt,
  bool started = true,
}) {
  var eligible = <LyricsSource>[
    for (var i = 0; i < sources.length; i++)
      if (sources[i].enabled &&
          (sources[i].item != null || (searchable && shownAt == null)) &&
          (shownAt == null || (sources[i].item != null && i < shownAt)))
        sources[i],
  ];
  bool closed(LyricsSource s) => s.item == null
      ? isSourceClosed(cache, s.id, now, duration, rejected)
      : isPlayingSourceClosed(cache, s, now, rejected);
  var open = [
    for (final s in eligible)
      if (!closed(s)) s,
  ];
  final held = !started && open.any((s) => s.item != null);
  if (held) {
    eligible = [
      for (final s in eligible)
        if (s.item == null || !open.contains(s)) s,
    ];
    open = [
      for (final s in open)
        if (s.item == null) s,
    ];
  }
  return OpenSources(eligible: eligible, open: open, held: held);
}
