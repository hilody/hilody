import '../../domain/online/lyrics_source.dart' show SourceProblem;
import '../../domain/online/playing_run.dart';
import 'source_run.dart';

/// The failure a failed run of a source shows as. One function for the
/// automatic job and the tapped fetch.
PlayingRunFailure failureOfKind(SourceFailKind kind) => switch (kind) {
  SourceFailKind.network => PlayingRunFailure.network,
  SourceFailKind.rateLimited => PlayingRunFailure.rateLimited,
  SourceFailKind.server || SourceFailKind.invalid => PlayingRunFailure.noAnswer,
};

/// The failure of a source left unasked.
PlayingRunFailure failureOfSkip(SourceSkip skip) => switch (skip) {
  SourceSkip.needsConfig => PlayingRunFailure.needsConfig,
  SourceSkip.paused => PlayingRunFailure.rateLimited,
  SourceSkip.busy ||
  SourceSkip.unavailable ||
  SourceSkip.pluginChanged => PlayingRunFailure.noAnswer,
};

/// The failure a source's standing problem shows as.
PlayingRunFailure failureOfProblem(SourceProblem p) => switch (p) {
  SourceProblem.needsConfig => PlayingRunFailure.needsConfig,
  SourceProblem.broken => PlayingRunFailure.noAnswer,
  SourceProblem.paused => PlayingRunFailure.rateLimited,
};

/// One run of an item; ends it through [PlayingSourceRuns].
class PlayingTicket {
  PlayingTicket._(this.key, this._serial);

  final String key;
  final int _serial;
  bool _ended = false;
}

/// Which runs of the track's own source go now and how the last one failed,
/// by item key. Lives as long as the app (like the backoff); [onChanged]
/// mirrors the map for the UI. A ticket that is not the latest of its key
/// changes nothing when it ends.
class PlayingSourceRuns {
  PlayingSourceRuns({required this.onChanged});

  final void Function(Map<String, PlayingRun>) onChanged;
  final _runs = <String, PlayingRun>{};
  final _latest = <String, int>{};
  int _serial = 0;

  bool isRunning(String key) => _runs[key]?.running ?? false;

  PlayingRun? of(String key) => _runs[key];

  Map<String, PlayingRun> get all => Map.unmodifiable(_runs);

  /// A run of [key] starts; the last failure stays.
  PlayingTicket begin(String key) {
    final ticket = PlayingTicket._(key, ++_serial);
    _latest[key] = ticket._serial;
    _set(key, PlayingRun(running: true, failure: _runs[key]?.failure));
    return ticket;
  }

  /// The run was left without an answer (cancelled, released): the old
  /// failure stays.
  void abandoned(PlayingTicket t) => _end(t, keep: true, failure: null);

  /// The source answered (lyrics or none): no failure to show.
  void answered(PlayingTicket t) => _end(t, keep: false, failure: null);

  void failed(PlayingTicket t, PlayingRunFailure failure) =>
      _end(t, keep: false, failure: failure);

  void _end(
    PlayingTicket t, {
    required bool keep,
    required PlayingRunFailure? failure,
  }) {
    if (t._ended) return;
    t._ended = true;
    if (_latest[t.key] != t._serial) return;
    _latest.remove(t.key);
    _set(t.key, PlayingRun(failure: keep ? _runs[t.key]?.failure : failure));
  }

  /// Forgets every failure (the sources changed); running ones keep running.
  void clearFailures() {
    var changed = false;
    for (final key in _runs.keys.toList()) {
      final run = _runs[key]!;
      if (run.failure == null) continue;
      changed = true;
      if (run.running) {
        _runs[key] = const PlayingRun(running: true);
      } else {
        _runs.remove(key);
      }
    }
    if (changed) onChanged(Map.unmodifiable(_runs));
  }

  void _set(String key, PlayingRun run) {
    final before = _runs[key];
    if (run.isEmpty) {
      if (_runs.remove(key) == null) return;
    } else {
      if (before == run) return;
      _runs[key] = run;
    }
    onChanged(Map.unmodifiable(_runs));
  }
}
