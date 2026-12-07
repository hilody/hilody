import '../../domain/online/lyrics_source.dart';

/// Shortest pause after a failed lookup of a source.
const minBackoff = Duration(seconds: 60);

/// Largest share of the wait added at random, so clients do not retry in step.
const maxBackoffJitter = 0.3;

/// A service's own wait request is kept within these bounds.
const minRetryAfter = Duration(seconds: 1);
const maxRetryAfter = Duration(minutes: 15);

/// Failures of one source over shown lyrics after which it rests for the song.
const maxTriesOverLyrics = 3;

/// How long a source rests for one song after [maxTriesOverLyrics] failures,
/// counted from the last one.
const songRest = Duration(minutes: 15);

/// In-memory pause of automatic lookups per source after a failure. An entry
/// whose time has passed is as good as none. A failing source pauses only
/// itself. The clock and the randomness are injected so tests are exact.
class OnlineBackoff {
  OnlineBackoff({required this._now, required this._random});

  final DateTime Function() _now;
  final double Function() _random;
  final _byId = <String, SourceBackoff>{};

  /// Failures over shown lyrics per song (job key) and source id: how many,
  /// and when the last one was. A record older than [songRest] counts as
  /// none and is dropped on the next [failedOver].
  final _over = <String, Map<String, _OverRecord>>{};

  /// Pauses [id] for [minBackoff], or for [retryAfter] (kept within
  /// [minRetryAfter]..[maxRetryAfter]) when that is longer, plus up to
  /// [maxBackoffJitter] of it. A pause never gets shorter. [network]: a
  /// network or service failure (else the source answered badly).
  void failed(String id, {required bool network, Duration? retryAfter}) {
    var wait = minBackoff;
    if (retryAfter != null) {
      final asked = retryAfter < minRetryAfter
          ? minRetryAfter
          : (retryAfter > maxRetryAfter ? maxRetryAfter : retryAfter);
      if (asked > wait) wait = asked;
    }
    final jitter = _random().clamp(0.0, 1.0);
    final until = _now().add(
      Duration(
        microseconds: (wait.inMicroseconds * (1 + jitter * maxBackoffJitter))
            .round(),
      ),
    );
    final current = _byId[id];
    if (current == null || until.isAfter(current.until)) {
      _byId[id] = SourceBackoff(until: until, network: network);
    }
  }

  /// The running pause of [id], or null.
  SourceBackoff? of(String id) {
    final b = _byId[id];
    return b != null && b.until.isAfter(_now()) ? b : null;
  }

  /// The running pauses by source id.
  Map<String, SourceBackoff> snapshot() {
    final now = _now();
    return {
      for (final e in _byId.entries)
        if (e.value.until.isAfter(now)) e.key: e.value,
    };
  }

  /// A failure of [id] for [song] (a job key) that happened while lyrics were
  /// on screen. After [maxTriesOverLyrics] of them the source rests for that
  /// song until [songRest] after the last one; failures older than that count
  /// as none, so two old ones never make the next one a rest. Nothing waits
  /// for the end of a rest: the next lookup after it may ask again.
  void failedOver(String song, String id) {
    final now = _now();
    _over.removeWhere((_, records) {
      records.removeWhere((_, r) => !r.last.add(songRest).isAfter(now));
      return records.isEmpty;
    });
    final records = _over.putIfAbsent(song, () => {});
    final failures = (records[id]?.failures ?? 0) + 1;
    records[id] = _OverRecord(failures, now);
  }

  /// The sources resting for [song] and until when.
  Map<String, DateTime> restingOf(String song) {
    final records = _over[song];
    if (records == null) return const {};
    final now = _now();
    return {
      for (final e in records.entries)
        if (e.value.failures >= maxTriesOverLyrics &&
            e.value.last.add(songRest).isAfter(now))
          e.key: e.value.last.add(songRest),
    };
  }

  /// Lifts every pause, count and rest (a manual retry, a new manual search).
  void clear() {
    _byId.clear();
    _over.clear();
  }
}

class _OverRecord {
  const _OverRecord(this.failures, this.last);

  final int failures;
  final DateTime last;
}
