import '../lyrics.dart';
import '../lyrics_status.dart';
import '../reading/lyrics_reading.dart';
import 'lookup_outcome.dart';
import 'lyrics_source.dart';
import 'online_lyrics_ref.dart';
import 'online_rows.dart';
import 'online_resolution_skips.dart';
import 'online_cache_pick.dart';
import 'open_sources.dart';

/// How long a "not found" answer is trusted before the source is asked again.
const notFoundTtl = Duration(days: 14);

/// The user's per-track choice; no choice is automatic selection.
enum LyricsChoice {
  /// "Không hiện lời".
  off,

  /// "Lời trong file": the file's lyrics win over a kept online copy.
  file,
}

/// What a track shows, and which sources a lookup still has to ask.
class LyricsResolution {
  const LyricsResolution(
    this.state, {
    this.sourcesToAsk = const [],
    this.wakeAt,
    this.ownPassedOver = false,
    this.held = false,
  });

  final TrackLyrics state;

  /// When the lookup should look again although nothing else changes: the
  /// live end's [LookupOutcome.wakeAt], or the retry time of a source that
  /// is open and cannot be asked yet, over cached lyrics. Null while
  /// something is being asked, and when only a change can bring a source
  /// back.
  final DateTime? wakeAt;

  /// Open sources to ask, in the user's order: not closed by a cache row, not
  /// paused, not in backoff, not needing configuration. Non-empty when a
  /// lookup has to start: [state] is [LyricsSearching], or cached lyrics are
  /// on screen and a source that can still improve them is to ask (plain
  /// lyrics, or timed ones of another or unknown length).
  final List<String> sourcesToAsk;

  bool get needsLookup => sourcesToAsk.isNotEmpty;

  /// [state] is [LyricsNotFound] although the track's own source is still
  /// open (it is in a wait, or its turn has not come): "not found" was shown
  /// while the source can still be asked. A caller that remembers it passes
  /// `ownAskedBefore` the next time, so the screen does not go back to
  /// "searching" when the source is asked.
  final bool ownPassedOver;

  /// Over cached lyrics: the track's own source can still give better ones and
  /// waits for playback to start ([OpenSources.held]).
  final bool held;

  /// Plugin-provided reading attached to the resolved online lyrics, if any.
  LyricsReading? get pluginReading => switch (state) {
    LyricsShown(:final lyrics) => lyrics.online?.reading,
    _ => null,
  };
}

/// [state] of an end or an ask without a spinner, with [ownPassedOver] set
/// when it is "not found" while a source with an item is in [open].
LyricsResolution _notFoundAware(
  TrackLyrics state,
  List<LyricsSource> open, {
  List<String> sourcesToAsk = const [],
  DateTime? wakeAt,
}) => LyricsResolution(
  state,
  sourcesToAsk: sourcesToAsk,
  wakeAt: wakeAt,
  ownPassedOver: state is LyricsNotFound && open.any((s) => s.item != null),
);

OnlineLyricsRef _pickRef(
  OnlinePick pick, {
  bool fromPlaying = false,
  bool withReading = false,
}) => OnlineLyricsRef(
  providerId: pick.providerId,
  providerName: pick.providerName,
  remoteId: pick.remoteId,
  remoteDurationMs: pick.remoteDurationMs,
  how: OnlineHow.kept,
  fromPlaying: fromPlaying,
  reading: withReading
      ? withPluginReadingName(pick.reading, pick.providerName)
      : null,
);

TrackLyrics? _fromPick(OnlinePick? pick, List<LyricsSource> sources) {
  if (pick == null || !pick.usable) return null;
  final text = pick.text;
  final ref = _pickRef(
    pick,
    fromPlaying: sources.any((s) => s.item != null && s.id == pick.providerId),
    withReading: text != null,
  );
  return text != null
      ? LyricsShown(onlineLyricsOf(text, ref))
      : LyricsInstrumental(ref);
}

/// Resolves what a track shows, the one place the order is written. Pure.
///
/// 1. [choice] `off`: off ([LyricsOff] holds what automatic would show).
/// 2. [choice] `file` with [local] lyrics: the file's, even with a [pin].
/// 3. a usable [pin]: the kept copy.
/// 4. [local] lyrics.
/// 4b. [sourcesLoaded] false: [LyricsLoading] (the plugin list or a plugin's
///    configuration is not known yet; nothing is asked).
/// 5. a cached result of a known source ([lyricsFromCache]: the best rank,
///    then the one saved first). It is shown whatever is still to ask and the
///    state is never [LyricsSearching]: [openSources] says which sources are
///    still asked: none over synced or instrumental results of this recording,
///    else all of them (except those that [resting] holds back).
/// 6. no source at all: [LyricsNoSource]; [autoOn] false: [LyricsNone] (auto
///    off).
/// 7. nothing eligible ([openSources]): the own source held back until
///    playback [started], else no lyrics plugin: [LyricsNoSource], else the
///    tags not [autoSearchable]: [LyricsNone] with `notSearchable`, else
///    [LyricsNotFound] with none asked.
/// 8. nothing open: every eligible source has a fresh miss: [LyricsNotFound]
///    (with no lyrics plugin: [LyricsNoSource], naming the own source that
///    missed).
/// 9. [lookup] of this track (while its wake time is still ahead): paused,
///    failed or not found.
/// 10. sources to ask: [LyricsSearching] with them; none left (every open
///    source is paused, in backoff or needs configuration): [endOutcome],
///    without any run. With a lyrics plugin eligible it shows what the
///    plugins give; the own source's trouble shows only in its own row.
///
/// The one exception to "searching" in step 10: a lyrics plugin is eligible,
/// every eligible plugin is closed (only the track's own source is open) and
/// the own source was asked before ([ownAskedBefore]: it failed on this very
/// value, or "not found" was already shown while it was open, see
/// [LyricsResolution.ownPassedOver]): the state is [LyricsNotFound] with the
/// same sources to ask. A retry of the source alone does not turn the screen
/// back to a spinner. The first ask still shows [LyricsSearching]; with no
/// plugin eligible nothing changes.
///
/// A cached result that [rejected] refuses is not shown and does not count as
/// a miss: its source is open again, so a lookup can reach the next candidate
/// (the gate already skips the refused result).
///
/// [sources] are the user's list for this track: the lyrics plugins in order,
/// the track's own source (with its item) in the place of its row. [backoff]
/// is the in-memory failure backoff by source id. [started] is whether
/// playback of the track has started; until then its own source is held back
/// (not asked, in no end). [resting] are the sources that failed too often
/// over shown lyrics for this song: only used while lyrics show. [cache] rows
/// of sources not in [sources] are ignored.
LyricsResolution resolveTrackLyrics({
  required LyricsChoice? choice,
  required OnlinePick? pin,
  required Lyrics? local,
  required List<OnlineCacheEntry> cache,
  required List<LyricsSource> sources,
  required bool autoOn,
  required bool autoSearchable,
  required DateTime now,
  bool started = true,
  Duration? trackDuration,
  Map<String, SourceBackoff> backoff = const {},
  LookupOutcome? lookup,
  RejectedResults rejected = const RejectedResults(),
  bool sourcesLoaded = true,
  bool ownAskedBefore = false,
  Set<String> resting = const {},
}) {
  final pinned = _fromPick(pin, sources);
  final cached = sourcesLoaded
      ? lyricsFromCache(cache, sources, trackDuration, rejected)
      : null;
  if (choice == LyricsChoice.off) {
    // What automatic selection would show.
    final available = switch ((pinned, cached)) {
      (LyricsShown(:final lyrics), _) => lyrics,
      _ when local != null => local,
      (_, LyricsShown(:final lyrics)) => lyrics,
      _ => null,
    };
    return LyricsResolution(LyricsOff(available));
  }
  if (choice == LyricsChoice.file && local != null) {
    return LyricsResolution(LyricsShown(local));
  }
  if (pinned != null) return LyricsResolution(pinned);
  if (local != null) return LyricsResolution(LyricsShown(local));

  // Before the plugin list and their configuration are known, an empty list
  // is not "no plugin" and no source may be asked.
  if (!sourcesLoaded) return const LyricsResolution(LyricsLoading());
  if (cached != null) {
    return _cachedResolution(
      cached,
      autoOn: autoOn,
      sources: sources,
      cache: cache,
      autoSearchable: autoSearchable,
      trackDuration: trackDuration,
      now: now,
      started: started,
      backoff: backoff,
      lookup: lookup,
      rejected: rejected,
      resting: resting,
    );
  }
  if (sources.isEmpty) return const LyricsResolution(LyricsNoSource());
  if (!autoOn) return const LyricsResolution(LyricsNone());

  final o = openSources(
    sources: sources,
    cache: cache,
    now: now,
    rejected: rejected,
    searchable: autoSearchable,
    started: started,
  );
  final plugins = [
    for (final s in sources)
      if (s.item == null) s,
  ];
  // The counts of the text: the lyrics plugins when there are any.
  final counted = plugins.isNotEmpty ? plugins : sources;
  final off = counted.where((s) => !s.enabled).length;
  final askedOf = o.eligible.any((s) => s.item == null)
      ? o.eligible.where((s) => s.item == null).length
      : o.eligible.length;
  if (o.eligible.isEmpty) {
    // Only the track's own source exists and it is held back: wait for it.
    if (o.held) {
      return const LyricsResolution(
        LyricsNone(reason: LyricsNoneReason.notPlaying),
      );
    }
    if (plugins.isEmpty) return const LyricsResolution(LyricsNoSource());
    if (!autoSearchable) {
      return const LyricsResolution(
        LyricsNone(reason: LyricsNoneReason.notSearchable),
      );
    }
    return LyricsResolution(LyricsNotFound(asked: 0, off: off));
  }
  if (o.open.isEmpty) {
    if (plugins.isEmpty) {
      return LyricsResolution(_noSourceOf(sources, cache, now));
    }
    return LyricsResolution(LyricsNotFound(asked: askedOf, off: off));
  }
  final outcome = _liveOutcome(lookup, now);
  if (outcome != null && outcome.overLyrics) {
    // The end was made over lyrics that are not shown yet (their row has not
    // reached the view): it says nothing about this screen. Keep searching;
    // every open source stays wanted, so an idle job restarts after
    // [minWake] and the walk sees the lyrics it saw before.
    return LyricsResolution(
      LyricsSearching(o.eligible.length),
      sourcesToAsk: [for (final s in o.open) s.id],
    );
  }
  if (outcome != null) {
    return _notFoundAware(
      stateOfOutcome(outcome, asked: askedOf, off: off),
      o.open,
      wakeAt: outcome.wakeAt,
    );
  }
  final ask = _askable(o.open, backoff, now);
  if (ask.isNotEmpty) {
    final onlyOwnOpen =
        o.eligible.any((s) => s.item == null) &&
        o.open.every((s) => s.item != null);
    if (ownAskedBefore && onlyOwnOpen) {
      return _notFoundAware(
        LyricsNotFound(asked: askedOf, off: off),
        o.open,
        sourcesToAsk: ask,
      );
    }
    return LyricsResolution(
      LyricsSearching(o.eligible.length),
      sourcesToAsk: ask,
    );
  }
  final end = endOutcome(
    eligible: o.eligible,
    open: o.open,
    backoff: backoff,
    now: now,
  );
  return _notFoundAware(
    stateOfOutcome(end, asked: askedOf, off: off),
    o.open,
    wakeAt: end.wakeAt,
  );
}

/// A cached result is on screen and stays until a source gives a better one.
/// What is still asked is [openSources] with that result as `shown`.
LyricsResolution _cachedResolution(
  TrackLyrics cached, {
  required bool autoOn,
  required List<LyricsSource> sources,
  required List<OnlineCacheEntry> cache,
  required bool autoSearchable,
  required Duration? trackDuration,
  required DateTime now,
  required bool started,
  required Map<String, SourceBackoff> backoff,
  required LookupOutcome? lookup,
  required RejectedResults rejected,
  required Set<String> resting,
}) {
  if (!autoOn) return LyricsResolution(cached);
  final o = openSources(
    sources: sources,
    cache: cache,
    now: now,
    rejected: rejected,
    searchable: autoSearchable,
    shown: cached,
    trackDuration: trackDuration,
    resting: resting,
    started: started,
  );
  if (o.open.isEmpty) return LyricsResolution(cached, held: o.held);
  final outcome = _liveOutcome(lookup, now);
  if (outcome != null) {
    return LyricsResolution(cached, wakeAt: outcome.wakeAt, held: o.held);
  }
  final ask = _askable(o.open, backoff, now);
  if (ask.isNotEmpty) {
    return LyricsResolution(cached, sourcesToAsk: ask, held: o.held);
  }
  return LyricsResolution(
    cached,
    wakeAt: earliestWake(o.open, backoff, now),
    held: o.held,
  );
}

/// Open sources that can be asked now, in order.
List<String> _askable(
  List<LyricsSource> open,
  Map<String, SourceBackoff> backoff,
  DateTime now,
) => [
  for (final s in open)
    if (s.askable && !_inBackoff(backoff[s.id], now)) s.id,
];

/// No lyrics plugin is installed; the own source is named when it answered
/// "no lyrics" for the track.
TrackLyrics _noSourceOf(
  List<LyricsSource> sources,
  List<OnlineCacheEntry> cache,
  DateTime now,
) {
  for (final s in sources) {
    if (s.item == null) continue;
    final missed = cache.any(
      (e) => e.providerId == s.id && !e.found && isCacheMiss(e, now),
    );
    if (missed) return LyricsNoSource(missedAt: s.name);
  }
  return const LyricsNoSource();
}

/// A recorded end is live until its [LookupOutcome.liveUntil].
LookupOutcome? _liveOutcome(LookupOutcome? lookup, DateTime now) {
  final until = lookup?.liveUntil;
  return until != null && !until.isAfter(now) ? null : lookup;
}

bool _inBackoff(SourceBackoff? b, DateTime now) =>
    b != null && b.until.isAfter(now);
