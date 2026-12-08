import '../lyrics_status.dart';
import 'lyrics_source.dart';
import 'online_cache_pick.dart';
import 'online_rows.dart';

/// Which sources a lookup of one track still has to ask.
class OpenSources {
  const OpenSources({
    required this.eligible,
    required this.open,
    required this.held,
    this.resting = const [],
  });

  /// Enabled sources that can be asked for this track, in the user's order.
  final List<LyricsSource> eligible;

  /// The [eligible] ones whose cache row does not close them yet and that do
  /// not rest.
  final List<LyricsSource> open;

  /// The track's own source is open but playback has not started: it is left
  /// out of [eligible] and [open] and is in no count or end until it has.
  final bool held;

  /// Sources that would be [open] but rest for this song (they failed too
  /// often while lyrics showed): in neither [eligible] nor [open].
  final List<LyricsSource> resting;
}

/// The one place that says what is left to ask; the resolution and the job
/// both call it with the same kinds of input, so they cannot disagree. What
/// is on screen ([shown], what `lyricsFromCache` returned) decides:
///
/// - nothing: every enabled source (a lyrics plugin only when the tags are
///   [searchable]); [resting] is ignored;
/// - plain lyrics: the same sources minus [resting]: a synced text may still
///   come from any of them;
/// - synced lyrics or the instrumental flag: only the track's own source, and
///   only when it stands above the shown result, minus [resting].
///
/// Closed ones are dropped: a plugin by [isSourceClosed] (while lyrics show,
/// any found row closes it), the own source by [isPlayingSourceClosed]. The
/// own source is held back until [started].
OpenSources openSources({
  required List<LyricsSource> sources,
  required List<OnlineCacheEntry> cache,
  required DateTime now,
  required RejectedResults rejected,
  required bool searchable,
  TrackLyrics? shown,
  Set<String> resting = const {},
  bool started = true,
}) {
  final kind = switch (shown) {
    LyricsShown(:final lyrics) => lyrics.synced ? _Shown.settled : _Shown.plain,
    LyricsInstrumental() => _Shown.settled,
    _ => _Shown.nothing,
  };
  final shownAt = kind == _Shown.nothing
      ? null
      : shownSourceIndex(shown, sources) ?? -1;
  bool eligibleAt(int i) {
    final s = sources[i];
    if (!s.enabled) return false;
    return switch (kind) {
      _Shown.nothing || _Shown.plain => s.item != null || searchable,
      _Shown.settled => s.item != null && i < shownAt!,
    };
  }

  bool rests(LyricsSource s) =>
      kind != _Shown.nothing && resting.contains(s.id);
  bool closed(LyricsSource s) => s.item == null
      ? isSourceClosed(
          cache,
          s.id,
          now,
          rejected,
          lyricsShown: kind != _Shown.nothing,
        )
      : isPlayingSourceClosed(cache, s, now, rejected);

  var eligible = <LyricsSource>[];
  var open = <LyricsSource>[];
  final rested = <LyricsSource>[];
  for (var i = 0; i < sources.length; i++) {
    if (!eligibleAt(i)) continue;
    final s = sources[i];
    if (closed(s)) {
      if (!rests(s)) eligible.add(s);
    } else if (rests(s)) {
      rested.add(s);
    } else {
      eligible.add(s);
      open.add(s);
    }
  }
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
  return OpenSources(
    eligible: eligible,
    open: open,
    held: held,
    resting: rested,
  );
}

/// What is on screen: nothing, plain lyrics, or lyrics that cannot be bettered
/// (synced, or the instrumental flag).
enum _Shown { nothing, plain, settled }
