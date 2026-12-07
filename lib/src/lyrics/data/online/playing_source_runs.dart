import 'dart:async';

import '../../domain/online/lyrics_source.dart';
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

/// One run of an item; ends it through [PlayingSourceRuns].
class PlayingTicket {
  PlayingTicket._(this.key, this._serial);

  final String key;
  final int _serial;
  bool _ended = false;
}

/// Which runs of the track's own source go now and how the last one failed,
/// by item key. Lives as long as the app (like the backoff); [onChanged]
/// mirrors the map for the UI.
///
/// One run per item at a time: the job waits for a tapped run ([whenEnded])
/// and a tap does nothing while one goes, so [begin] of a running key is a
/// bug. A ticket that is not the latest of its key changes nothing when it
/// ends.
class PlayingSourceRuns {
  PlayingSourceRuns({required this.onChanged});

  final void Function(Map<String, PlayingRun>) onChanged;
  final _runs = <String, PlayingRun>{};
  final _latest = <String, int>{};
  final _waiters = <String, Completer<PlayingRunEnd>>{};
  int _serial = 0;

  bool isRunning(String key) => _runs[key]?.running ?? false;

  PlayingRun? of(String key) => _runs[key];

  Map<String, PlayingRun> get all => Map.unmodifiable(_runs);

  /// Completes when the run going for [key] ends, with how; null when none
  /// goes. Every way a run can end completes it.
  Future<PlayingRunEnd>? whenEnded(String key) => _waiters[key]?.future;

  /// A run of [key] starts; the last failure stays.
  PlayingTicket begin(String key) {
    assert(!isRunning(key), 'two runs of one item at once');
    // A run that is still marked (a release build never gets here) is
    // superseded: whoever waits on it goes on.
    _waiters.remove(key)?.complete(PlayingRunEnd.abandoned);
    final ticket = PlayingTicket._(key, ++_serial);
    _latest[key] = ticket._serial;
    _waiters[key] = Completer<PlayingRunEnd>();
    final old = _runs[key];
    _set(
      key,
      PlayingRun(
        running: true,
        failure: old?.failure,
        failureOn: old?.failureOn,
      ),
    );
    return ticket;
  }

  /// The run was left without an answer (cancelled, released): the old
  /// failure stays.
  void abandoned(PlayingTicket t) => _end(t, PlayingRunEnd.abandoned);

  /// The source answered (lyrics or none): no failure to show.
  void answered(PlayingTicket t) => _end(t, PlayingRunEnd.answered);

  /// The run failed; [on] is the source value it was seen on.
  void failed(PlayingTicket t, PlayingRunFailure failure, LyricsSource on) =>
      _end(t, PlayingRunEnd.failed, failure: failure, on: on);

  void _end(
    PlayingTicket t,
    PlayingRunEnd how, {
    PlayingRunFailure? failure,
    LyricsSource? on,
  }) {
    if (t._ended) return;
    t._ended = true;
    if (_latest[t.key] != t._serial) return;
    _latest.remove(t.key);
    final old = _runs[t.key];
    _set(t.key, switch (how) {
      PlayingRunEnd.abandoned => PlayingRun(
        failure: old?.failure,
        failureOn: old?.failureOn,
      ),
      PlayingRunEnd.answered => const PlayingRun(),
      PlayingRunEnd.failed => PlayingRun(failure: failure, failureOn: on),
    });
    _waiters.remove(t.key)?.complete(how);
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
