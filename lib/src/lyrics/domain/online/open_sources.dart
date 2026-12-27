import '../lyrics_status.dart';
import 'lyrics_source.dart';
import 'online_cache_pick.dart';
import 'online_lyrics_ref.dart';
import 'online_rows.dart';

/// Which sources a lookup of one track still has to ask.
class OpenSources {
  const OpenSources({
    required this.eligible,
    required this.open,
    required this.held,
    this.resting = const [],
  });

  /// Sources that can be asked for this track, in order.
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
/// - nothing: every source (a lyrics plugin only when the tags are
///   [searchable]); [resting] is ignored;
/// - plain lyrics: the same sources minus [resting]: a synced text may still
///   come from any of them;
/// - synced lyrics or the instrumental flag of another or unknown length
///   (against [trackDuration]): as for plain lyrics, but a "not found" row
///   closes its source whatever its age;
/// - synced lyrics or the instrumental flag of this recording
///   ([sameRecording]): none.
///
/// While synced lyrics of another or unknown length show, a source that is
/// [LyricsSource.neverTimed] is in no list unless it is closed already.
///
/// Where a source stands in [sources] does not matter. Closed ones are
/// dropped: a plugin by [isSourceClosed] (while lyrics show, any found row
/// closes it), the own source by [isPlayingSourceClosed]. The own source is
/// held back until [started].
OpenSources openSources({
  required List<LyricsSource> sources,
  required List<OnlineCacheEntry> cache,
  required DateTime now,
  required RejectedResults rejected,
  required bool searchable,
  TrackLyrics? shown,
  Duration? trackDuration,
  Set<String> resting = const {},
  bool started = true,
}) {
  _Shown timed(OnlineLyricsRef? ref) =>
      ref != null && sameRecording(ref, trackDuration)
      ? _Shown.settled
      : _Shown.inexact;
  final kind = switch (shown) {
    LyricsShown(:final lyrics) =>
      lyrics.synced ? timed(lyrics.online) : _Shown.plain,
    LyricsInstrumental(:final ref) => timed(ref),
    _ => _Shown.nothing,
  };
  if (kind == _Shown.settled) {
    return const OpenSources(eligible: [], open: [], held: false);
  }

  bool rests(LyricsSource s) =>
      kind != _Shown.nothing && resting.contains(s.id);
  final missesStay = kind == _Shown.inexact;
  // Not for an instrumental flag: any lyrics would better it.
  final needsTimed = missesStay && shown is LyricsShown;
  bool closed(LyricsSource s) => s.item == null
      ? isSourceClosed(
          cache,
          s.id,
          now,
          rejected,
          lyricsShown: kind != _Shown.nothing,
          missesStay: missesStay,
        )
      : isPlayingSourceClosed(cache, s, now, rejected, missesStay: missesStay);

  var eligible = <LyricsSource>[];
  var open = <LyricsSource>[];
  final rested = <LyricsSource>[];
  for (final s in sources) {
    if (!s.enabled || (s.item == null && !searchable)) continue;
    if (closed(s)) {
      if (!rests(s)) eligible.add(s);
    } else if (needsTimed && s.neverTimed) {
      continue;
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

/// What is on screen: nothing, plain lyrics, timed lyrics or an instrumental
/// flag that may be of another recording, or one of this recording.
enum _Shown { nothing, plain, inexact, settled }
