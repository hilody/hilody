import 'dart:async';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../media/domain/track_id.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../data/match/play_matcher.dart';
import '../../domain/match/play_result.dart';
import 'list_feeder.dart' show MatchSong;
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
  const MatchAllRunning(super.done);
}

/// Stopped at song [done]; [MatchAll.start] goes on from it.
final class MatchAllFailed extends MatchAllState {
  const MatchAllFailed(super.done, {this.offline = false});

  final bool offline;
}

final class MatchAllDone extends MatchAllState {
  const MatchAllDone(
    super.done, {
    required this.ids,
    required this.skipped,
    required this.noPlayer,
  });

  /// The versions, in the songs' order; two songs may share one.
  final List<TrackId> ids;

  /// Songs with no version to take.
  final int skipped;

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
      if (!cancelled) state.value = MatchAllFailed(_at);
    } finally {
      _running = false;
    }
  }

  /// Null when cancelled.
  Future<MatchAllState?> _run() async {
    final sources = await loadPlayingSources(_container);
    while (!cancelled && _at < songs.length) {
      final song = songs[_at];
      PlayMatchResult result;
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
        // One song that cannot be looked up is one more without a version.
        _log.warning('a lookup of a list failed: ${e.runtimeType}');
        result = const NotFound();
      }
      if (cancelled) return null;
      final until = restingUntil(result);
      if (until != null) {
        if (_waited == _at) {
          _waitingHelps = false;
        } else if (_waitingHelps &&
            until.difference(DateTime.now()) <= longestMatchWait) {
          _waited = _at;
          await _rest(until);
          continue;
        }
      }
      switch (result) {
        case Matched(:final track):
          _ids.add(track);
        case Unsure() || NotFound() || MatchAbandoned():
          _skipped++;
        case NoPlayer():
          _skipped++;
          _noPlayer = true;
        case Offline():
          return MatchAllFailed(_at, offline: true);
        case RateLimited():
          return MatchAllFailed(_at);
      }
      state.value = MatchAllRunning(++_at);
    }
    if (cancelled) return null;
    return MatchAllDone(
      _at,
      ids: List.unmodifiable(_ids),
      skipped: _skipped,
      noPlayer: _noPlayer,
    );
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
