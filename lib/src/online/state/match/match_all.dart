import 'dart:async';
import 'dart:math' show max;

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../media/domain/track_id.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../data/match/play_matcher.dart';
import '../../domain/match/play_result.dart';
import 'list_feeder.dart' show MatchSong, feedGiveUpAfter;
import 'match_states.dart';

final _log = Logger('online.match');

/// Most songs one action looks up.
const maxMatchedSongs = 200;

/// The longest rest of a source a run sits out; a quota gone for the day must
/// not hold it.
const longestMatchWait = Duration(minutes: 2);

/// [done] songs were looked up.
sealed class MatchAllState {
  const MatchAllState(this.done);

  final int done;
}

final class MatchAllRunning extends MatchAllState {
  const MatchAllRunning(super.done, {this.waitMinutes});

  /// About how long a resting source is being waited for; null when not.
  final int? waitMinutes;
}

/// Why a run stopped: no network, every source rests, no source could be
/// asked for [feedGiveUpAfter] songs in a row, or the sources were not read.
enum MatchAllStop { offline, limited, broken, unread }

/// Stopped at song [done]; [MatchAll.start] goes on from it.
final class MatchAllFailed extends MatchAllState {
  const MatchAllFailed(super.done, this.reason);

  final MatchAllStop reason;
}

final class MatchAllDone extends MatchAllState {
  const MatchAllDone(
    super.done, {
    required this.ids,
    required this.skipped,
    required this.unreached,
    required this.noPlayer,
  });

  /// The versions, in the songs' order; two songs may share one.
  final List<TrackId> ids;

  /// Songs with no version to take.
  final int skipped;

  /// Songs with none taken while a source could not answer: they may have one.
  final int unreached;

  /// Some song had nowhere at all to be looked up.
  final bool noPlayer;
}

/// Looks up a version of each song of a view-only source, one at a time, as
/// background lookups: nothing is played, asked or paused. It writes only what
/// a lookup remembers; what is done with [MatchAllDone.ids] is the caller's.
class MatchAll {
  MatchAll(this._container, List<MatchSong> songs)
    : songs = songs.take(maxMatchedSongs).toList(),
      capped = songs.length > maxMatchedSongs;

  final ProviderContainer _container;
  final List<MatchSong> songs;

  /// Songs after the first [maxMatchedSongs] were left out.
  final bool capped;

  final state = ValueNotifier<MatchAllState>(const MatchAllRunning(0));

  final _cancel = RunCancel();
  final _ids = <TrackId>[];
  var _at = 0;
  var _skipped = 0;
  var _unreached = 0;

  /// Songs in a row, up to [_at], that nothing answered for.
  var _streak = 0;
  var _noPlayer = false;
  var _running = false;

  /// The song a resting source was waited for; no more waits once one did not
  /// help.
  int? _waited;
  var _waitingHelps = true;

  bool get cancelled => _cancel.isCancelled;

  void cancel() => _cancel.cancel();

  /// Runs from the first song not looked up yet.
  Future<void> start() async {
    if (_running || cancelled) return;
    _running = true;
    state.value = MatchAllRunning(_at);
    try {
      final end = await _run();
      if (end != null && !cancelled) state.value = end;
    } on Object catch (e) {
      _log.warning('matching a list failed: ${e.runtimeType}');
      if (!cancelled) {
        state.value = MatchAllFailed(_at, MatchAllStop.broken);
      }
    } finally {
      _running = false;
    }
  }

  /// Null when cancelled.
  Future<MatchAllState?> _run() async {
    final List<String> sources;
    try {
      sources = await loadPlayingSources(_container);
    } on Object catch (e) {
      _log.warning('playing sources were not read: ${e.runtimeType}');
      return MatchAllFailed(_at, MatchAllStop.unread);
    }
    while (!cancelled && _at < songs.length) {
      final song = songs[_at];
      PlayMatchResult result;
      var threw = false;
      try {
        result = await _container
            .read(matchControllerProvider.notifier)
            .lookUp(
              song.key,
              song.wanted,
              sources: sources,
              background: true,
              keep: true,
              cancel: _cancel,
            );
      } on Object catch (e) {
        _log.warning('a lookup of a list failed: ${e.runtimeType}');
        result = const NotFound();
        threw = true;
      }
      if (cancelled) return null;
      final until = restingUntil(result);
      if (until != null) {
        if (_waited == _at) {
          _waitingHelps = false;
        } else if (_waitingHelps) {
          final wait = until.difference(DateTime.now());
          if (wait <= longestMatchWait) {
            _waited = _at;
            state.value = MatchAllRunning(
              _at,
              waitMinutes: max(1, (wait.inSeconds + 59) ~/ 60),
            );
            await _rest(until);
            if (!cancelled) state.value = MatchAllRunning(_at);
            continue;
          }
        }
      }
      switch (result) {
        case Matched(:final track):
          _ids.add(track);
          _streak = 0;
        // A source that did not answer may have the song.
        case Unsure() || NotFound() when threw || result.failed.isNotEmpty:
          _unreached++;
          // One broken source among several does not stop the run.
          final nobody = threw || result.failed.length >= sources.length;
          _streak = nobody ? _streak + 1 : 0;
        case Unsure() || NotFound() || MatchAbandoned():
          _skipped++;
          _streak = 0;
        case NoPlayer():
          _skipped++;
          _streak = 0;
          _noPlayer = true;
        case Offline():
          return _stop(MatchAllStop.offline);
        case RateLimited():
          return _stop(MatchAllStop.limited);
      }
      _at++;
      if (_streak >= feedGiveUpAfter) return _stop(MatchAllStop.broken);
      state.value = MatchAllRunning(_at);
    }
    if (cancelled) return null;
    return MatchAllDone(
      _at,
      ids: List.unmodifiable(_ids),
      skipped: _skipped,
      unreached: _unreached,
      noPlayer: _noPlayer,
    );
  }

  /// The songs in a row that nothing answered for were not searched: Try again
  /// starts from the first of them.
  MatchAllFailed _stop(MatchAllStop reason) {
    _at -= _streak;
    _unreached -= _streak;
    _streak = 0;
    return MatchAllFailed(_at, reason);
  }

  Future<void> _rest(DateTime until) async {
    var wait = until.difference(DateTime.now());
    if (wait < backgroundGap) wait = backgroundGap;
    final over = Completer<void>();
    void finish() {
      if (!over.isCompleted) over.complete();
    }

    final timer = Timer(wait, finish);
    final unlink = _cancel.listen(finish);
    await over.future;
    timer.cancel();
    unlink();
  }
}
