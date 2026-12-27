import 'dart:async';

import 'package:logging/logging.dart';

import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/online/lyrics_source.dart';
import '../../domain/online/playing_run.dart';
import 'playing_source_runs.dart';
import 'run_online_lookup.dart';
import 'source_run.dart';

final _log = Logger('online_lookups');

/// One question of a walk to one source.
class SourceQuestion {
  SourceQuestion(this.source, {required this.overLyrics, this.ticket});

  final LyricsSource source;

  /// Lyrics were on screen when the question began.
  final bool overLyrics;

  /// The run of the track's own source; null for a lyrics plugin.
  final PlayingTicket? ticket;

  final cancel = RunCancel();
  late final SourceLookup answer;
}

/// The questions of one walk that go at once, and what wakes the walk: an
/// answer, the end of a tapped run it waits for, or [wake]. A question the walk
/// drops is cancelled and never waited for; what it returns later is thrown
/// away. A ticket ends when its own run returns, or here when the answer is
/// dropped before the walk took it.
class LookupRuns {
  LookupRuns(this._ownRuns, this._onTapWait);

  final PlayingSourceRuns _ownRuns;

  /// Told +1 when a wait for a tapped run begins and -1 when it is over.
  final void Function(int change) _onTapWait;

  final _going = <String, SourceQuestion>{};
  final _answered = <SourceQuestion>[];
  var _woken = Completer<void>();
  bool _waitsForTap = false;
  bool _closed = false;

  /// Questions that have not returned and were not cancelled.
  int get going => _going.length;

  bool get waitsForTap => _waitsForTap;

  /// Forgets earlier wakes: call before reading what the next step looks at.
  void arm() => _woken = Completer<void>();

  void wake() {
    if (!_woken.isCompleted) _woken.complete();
  }

  Future<void> get woken => _woken.future;

  /// Sends [question]. An error of [run] is a failure of that source only.
  void ask(
    SourceQuestion question,
    Future<SourceLookup> Function(RunCancel) run,
  ) {
    _going[question.source.id] = question;
    unawaited(
      run(question.cancel).then(
        (answer) => _done(question, answer),
        onError: (Object e) {
          _log.warning('Lyrics source failed: ${e.runtimeType}');
          _done(question, const LookupSourceFailed(SourceFailKind.invalid));
        },
      ),
    );
  }

  /// The oldest answer not taken yet. Its ticket is the caller's from now on.
  SourceQuestion? take() => _answered.isEmpty ? null : _answered.removeAt(0);

  /// Waits for the tapped run [end] of the track's own source.
  void awaitTap(Future<PlayingRunEnd> end, void Function() onFailed) {
    if (_waitsForTap) return;
    _waitsForTap = true;
    _onTapWait(1);
    unawaited(
      end.then((how) {
        if (_closed) return;
        _waitsForTap = false;
        _onTapWait(-1);
        if (how == PlayingRunEnd.failed) onFailed();
        wake();
      }),
    );
  }

  /// Drops every question, going or answered, to a source outside [open].
  void keepOnly(Set<String> open) {
    final dropped = [
      for (final q in _answered)
        if (!open.contains(q.source.id)) q,
    ];
    _answered.removeWhere(dropped.contains);
    for (final id in [..._going.keys]) {
      if (!open.contains(id)) _going.remove(id)?.cancel.cancel();
    }
    dropped.forEach(_end);
  }

  /// The walk is over: cancels what still goes.
  void close() {
    _closed = true;
    keepOnly(const {});
    if (!_waitsForTap) return;
    _waitsForTap = false;
    _onTapWait(-1);
  }

  void _done(SourceQuestion question, SourceLookup answer) {
    // Dropped by the walk: the answer counts for nothing.
    if (!identical(_going[question.source.id], question)) {
      _end(question);
      return;
    }
    _going.remove(question.source.id);
    _answered.add(question..answer = answer);
    wake();
  }

  void _end(SourceQuestion question) {
    final ticket = question.ticket;
    if (ticket != null) _ownRuns.abandoned(ticket);
  }
}
